class Agenda::BookingManagement
  def initialize(calendar, token)
    @calendar = calendar
    @event = Agenda::ManagementLink.resolve!(calendar, token)
    @token = token
    @ids = @event.quote.fetch('items').pluck('id')
  end

  def details
    return stay_details if @event.stay_service_id?

    @calendar.details.slice(:time_zone, :today).merge(
      name: @event.guest_name, date: @event.starts_at.in_time_zone(@calendar.zone).to_date,
      starts_at: @event.starts_at, ends_at: @event.ends_at,
      services: @event.quote.fetch('items').pluck('name'), duration: @event.quote.fetch('duration'),
      provider: @event.account_user&.user&.available_name, provider_key: provider_key(@event.account_user_id),
      providers: provider_options, revision: revision
    )
  end

  def slots(attributes)
    validate_revision!(attributes)
    return stay.dates(attributes.slice(:date), nights: @event.quote.fetch('nights')) if @event.stay_service_id?

    selection = availability(provider!(attributes))
    return selection.week(Date.iso8601(attributes.require(:date))) unless attributes[:starts_at]

    id = selection.provider_at(Time.rfc3339(attributes.require(:starts_at)).utc)
    { key: provider_key(id), name: @calendar.account.account_users.find(id).user.available_name }
  end

  # The controller holds the same calendar lock as a new booking.
  def change!(attributes)
    @event.lock!
    validate_revision!(attributes)
    case attributes.require(:operation)
    when 'cancel'
      @event.destroy!
    when 'reschedule'
      return move_stay!(attributes) if @event.stay_service_id?

      provider = provider!(attributes)
      start = Time.rfc3339(attributes.require(:starts_at)).utc
      provider_id = availability(provider).provider_at(start)
      raise ArgumentError if start == @event.starts_at && @event.account_user_id == provider_id

      @event.update!(account_user_id: provider_id, starts_at: start, ends_at: start + @event.quote.fetch('duration').minutes)
    else
      raise ArgumentError
    end
  end

  private

  def stay
    Agenda::Stay.new(@calendar, @event.stay_service, reservation: @event)
  end

  def stay_details
    @calendar.details.slice(:time_zone, :today).merge(
      @event.quote.slice('nights', 'arrival', 'departure', 'guest_count').symbolize_keys,
      requested_dates: @event.change_request&.quote&.slice('arrival', 'departure'),
      name: @event.guest_name, services: [@event.title], revision: revision, starts_at: @event.starts_at, ends_at: @event.ends_at,
      check_in: @event.stay_service.check_in, check_out: @event.stay_service.check_out
    )
  end

  def move_stay!(attributes)
    raise ArgumentError if attributes[:provider_key].present?
    raise CustomExceptions::Agenda::Unavailable if @event.change_request

    next_stay = stay.select!(attributes)
    expected = next_stay.details
    raise ArgumentError unless @event.quote.fetch('nights') == next_stay.nights && next_stay.starts_at != @event.starts_at
    raise CustomExceptions::Agenda::Unavailable unless expected.slice(:check_in, :check_out).all? { |k, v| attributes[k] == v }

    Agenda::StayReview.new(@event).propose!(next_stay)
  end

  def revision
    Digest::SHA256.hexdigest([@token, @event.cache_key_with_version].join)
  end

  def validate_revision!(attributes)
    raise CustomExceptions::Agenda::Unavailable unless @event.starts_at.future? && attributes.require(:revision) == revision
  end

  def availability(provider = nil)
    Agenda::Availability.new(@calendar, { service_ids: @ids }, reservation: @event, provider: provider)
  end

  def provider_key(id)
    Digest::SHA256.hexdigest([@token, id].join)
  end

  def providers
    @calendar.account.account_users.where(id: availability.providers).includes(:user)
  rescue ActiveRecord::RecordNotFound
    # A retired service cannot be rebooked. Its original appointment can still be cancelled.
    AccountUser.none
  end

  def provider_options
    providers.map { |member| { name: member.user.available_name, key: provider_key(member.id) } }
  end

  def provider!(attributes)
    key = attributes.require(:provider_key)
    return if key == 'any'

    providers.find { |member| provider_key(member.id) == key } || raise(CustomExceptions::Agenda::Unavailable)
  end
end
