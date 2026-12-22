class Api::V1::Accounts::Agenda::CalendarsController < Api::V1::Accounts::Agenda::BaseController
  def show
    return render json: overview unless permitted?('settings_agenda_manage')

    render json: overview.merge(pending_count: calendar.events.where(kind: 'stay_request').count)
  end

  def settings
    render json: overview.merge(booking_settings).merge(business_hours: calendar.business_hours,
                                                        manage_agents: permitted?('settings_agents_manage'),
                                                        coupons: calendar.coupons.order(:code).map(&:details))
  end

  def update
    ::Agenda::Calendar.write(Current.account) do |record|
      record.update!(params.permit(:time_zone, :published))
      if params.key?(:slug)
        ::Agenda::BookingLink.select!(record, params.permit(:slug)[:slug].to_s)
      elsif record.published? && record.booking_links.empty?
        ::Agenda::BookingLink.select!(record, ::Agenda::BookingLink.suggest(Current.account))
      end
    end
    head :no_content
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
    raise if e.is_a?(ActiveRecord::RecordInvalid) && !e.record.is_a?(::Agenda::BookingLink)

    render json: { error: 'invalid_slug' }, status: :unprocessable_entity
  end

  def business_hours
    rows = params[:unrestricted] == true ? nil : ::Agenda::WorkingHours.validate!(params[:shifts])
    ::Agenda::Calendar.write(Current.account) { |record| record.update!(business_hours: rows) }
    head :no_content
  end

  private

  def booking_settings
    link = calendar.booking_links.find_by(current: true)
    captcha = ::Agenda::Captcha.new
    { captcha_configured: captcha.configured?, captcha_unavailable: captcha.unavailable?, published: calendar.published?,
      slug: link&.slug || ::Agenda::BookingLink.suggest(Current.account),
      booking_path: (agenda_booking_path(link&.slug || calendar.public_id) if calendar.published?) }
  end

  def required_permission
    action_name == 'show' ? 'agenda_manage' : super
  end

  def overview
    calendar.details.merge(messaging: ::Agenda.messaging?(Current.account), admin: admin?, member_id: Current.account_user.id,
                           providers: provider_details, services: service_details)
  end

  def provider_details
    members = action_name == 'settings' ? Current.account.account_users : providers
    members.includes(:user).order(:id).map do |member|
      { id: member.id, user_id: member.user_id, name: member.user.name, enabled: ::Agenda.enabled?(member) }
    end
  end

  def service_details
    all_services = admin? || action_name == 'settings'
    calendar.services.includes(:assignments).order(:name).filter_map do |service|
      ids = service.assignments.map(&:account_user_id)
      unless all_services
        ids &= [Current.account_user.id]
        next if ids.empty? && !service.stay?
      end

      service.details.merge(provider_ids: ids, active: service.active?)
    end
  end
end
