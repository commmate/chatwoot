class Public::BookingsController < PublicController
  wrap_parameters format: []
  rate_limit to: 20, within: 5.minutes, name: 'coupon', only: :quote, store: Rack::Attack.cache.store
  rate_limit to: 60, within: 1.minute, name: 'browse', store: Rack::Attack.cache.store
  rate_limit to: 8, within: 5.minutes, name: 'book', only: [:create, :change], store: Rack::Attack.cache.store
  rate_limit to: 20, within: 5.minutes, name: 'management', only: [:details, :change], store: Rack::Attack.cache.store
  before_action :load_calendar
  before_action :verify_captcha, only: [:create, :change]
  before_action :set_language, only: [:show, :manage]

  rescue_from CustomExceptions::Agenda::InvalidCoupon do
    render json: { error: 'invalid_coupon' }, status: :unprocessable_entity
  end
  rescue_from ArgumentError, ActiveRecord::RecordInvalid, ActionController::ParameterMissing do
    head :unprocessable_entity
  end
  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end
  rescue_from CustomExceptions::Agenda::Unavailable do
    head :conflict
  end

  def show
    if @calendar
      services = @calendar.public_services.order(:name)
      @details = @calendar.details.merge(name: @calendar.account.name, services: services.map(&:details),
                                         site_key: captcha.site_key, messaging: Agenda.messaging?(@calendar.account))
      @details = { captcha_unavailable: true } if captcha.unavailable?
    end
    render :show, layout: false, status: @calendar ? :ok : :not_found
  end

  def manage
    @details = { manage: true, site_key: captcha.site_key, captcha_unavailable: captcha.unavailable? } if @calendar
    render :show, layout: false, status: @calendar ? :ok : :not_found
  end

  def details
    render json: management.details
  end

  def change_slots
    render json: management.slots(params.permit(:date, :provider_key, :revision, :arrival, :starts_at))
  end

  def change
    with_published_calendar do
      management.change!(params.permit(:operation, :revision, :starts_at, :provider_key, :arrival, :departure, :check_in, :check_out))
    end
    head :no_content
  end

  def nights
    selection = Agenda::Stay.new(@calendar, @calendar.public_services.find(params.require(:service_id)))
    render json: selection.dates(params.permit(:date, :arrival))
  end

  def providers
    selection = Agenda::Availability.new(@calendar, params.permit(:provider_key, service_ids: []))
    return render json: selection.provider_options unless params[:starts_at]

    render json: selection.preview(Time.rfc3339(params.require(:starts_at)).utc)
  end

  def slots
    selection = Agenda::Availability.new(@calendar, params.permit(:provider_key, service_ids: []))
    render json: selection.week(Date.iso8601(params[:date].to_s))
  end

  def quote
    attributes = params.permit(:coupon, :arrival, :departure, :guest_count, :rate_version, service_ids: [])
    render json: Agenda::Quote.new(@calendar, attributes).details
  end

  def create
    attributes = params.permit(:request_id, :provider_key, :subtotal_cents, :total_cents, :currency, :coupon, :guest_name, :guest_phone, :guest_email,
                               :starts_at, :duration, :arrival, :departure, :check_in, :check_out, :nights, :guest_count, :rate_version,
                               :whatsapp_consent, service_ids: [])
    event = with_published_calendar { Agenda::Booking.new(@calendar, attributes).appointment! }
    render json: event.stay_request? ? event.quote.merge(status: 'pending') : event.quote, status: :created
  end

  private

  def management
    Agenda::BookingManagement.new(@calendar, request.headers['X-Booking-Token'])
  end

  def set_language
    language = params[:locale].presence || request.headers['Accept-Language'].to_s.split(',').first.presence || @calendar&.account&.locale
    @language = language.to_s.match?(/\Apt(?:[-_;]|$)/i) ? 'pt-BR' : 'en'
  end

  def with_published_calendar
    @calendar.with_lock do
      raise ActiveRecord::RecordNotFound unless @calendar.published? && Agenda.available?(@calendar.account.reload)

      yield
    end
  end

  def verify_captcha
    case captcha.verify(params.permit(:h_captcha_client_response)[:h_captcha_client_response])
    when :verified then nil
    when :invalid then head :forbidden
    else render json: { error: 'captcha_unavailable' }, status: :service_unavailable
    end
  end

  def captcha
    @captcha ||= Agenda::Captcha.new
  end

  def load_calendar
    response.headers['Cache-Control'] = 'no-store'
    calendars = Agenda::Calendar.joins(:account).merge(Account.active).where(published: true)
    token = params[:token]
    @calendar = if token.match?(Agenda::BookingLink::UUID)
                  calendars.find_by(public_id: token)
                else
                  calendars.joins(:booking_links).find_by(agenda_booking_links: { slug: token })
                end
    @calendar = nil unless @calendar && Agenda.available?(@calendar.account)
    head :not_found unless @calendar || %w[show manage].include?(action_name)
  end
end
