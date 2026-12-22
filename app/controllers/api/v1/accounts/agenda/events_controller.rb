class Api::V1::Accounts::Agenda::EventsController < Api::V1::Accounts::Agenda::BaseController
  before_action :require_messaging, only: [:destination, :review_options, :send_review]

  def index
    events = params[:pending] == 'true' ? requests_for_review : weekly_events
    events = events.includes(:contact, :original_event, :stay_service, { stay_notices: :message }, deliveries: :automation_rule).order(:starts_at)
    inventories = {}
    render json: events.map { |event| event_details(event, inventories) }
  end

  def contacts
    query = ActiveRecord::Base.sanitize_sql_like(params.require(:q).to_s.strip)
    render json: visible_contacts.where('contacts.name ILIKE ?', "%#{query}%").order(:name).limit(20).select(:id, :name)
  end

  def nights
    selection = ::Agenda::Stay.new(calendar, calendar.bookable_services.find(params.require(:service_id)))
    render json: selection.dates(params.permit(:date, :arrival))
  end

  def slots
    attributes = params.permit(:provider_id, service_ids: [])
    selection = ::Agenda::Availability.new(calendar, attributes, include_hidden: true, provider: appointment_provider(attributes[:provider_id]))
    render json: selection.week(Date.iso8601(params[:date].to_s))
  end

  def create
    attributes = params.permit(:subtotal_cents, :total_cents, :currency, :kind, :title, :location, :contact_id, :starts_at, :duration, :provider_id,
                               :arrival, :departure, :check_in, :check_out, :nights, :guest_count, :rate_version, service_ids: [])
    contact = visible_contacts.find(attributes[:contact_id]) if attributes[:contact_id].present?
    event = ::Agenda::Calendar.write(Current.account) do |record|
      booking = ::Agenda::Booking.new(record, attributes)
      if attributes[:kind] == 'block'
        raise ArgumentError if attributes[:arrival].blank?

        booking.appointment!(staff: Current.account_user)
      elsif attributes[:kind] == 'appointment'
        create_appointment(booking, attributes, contact)
      else
        booking.event!(provider: schedulable_providers.find(attributes.require(:provider_id)), contact: contact)
      end
    end
    render json: event.details, status: :created
  end

  def review
    raise Pundit::NotAuthorizedError unless permitted?('settings_agenda_manage')

    ::Agenda::Calendar.write(Current.account) do |record|
      request = visible_events(record).lock.find(params[:id])
      ::Agenda::StayReview.new(request).decide!(params.permit(:decision, :channels_checked))
    end
    head :no_content
  rescue CustomExceptions::Agenda::InvalidCoupon
    render json: { error: 'coupon_changed' }, status: :conflict
  end

  def complete
    appointment.with_lock do
      raise CustomExceptions::Agenda::Unavailable if appointment.starts_at.future? || appointment.change_request

      appointment.update!(completed_at: Time.current) unless appointment.completed_at?
    end
    head :no_content
  end

  def review_options
    render json: ::Agenda::ReviewMessage.new(appointment, Current.account_user).options
  end

  def send_review
    appointment.with_lock do
      ::Agenda::ReviewMessage.new(appointment, Current.account_user).send!(params.permit(:template_id, :version, :revision))
    end
    head :created
  end

  def destination
    event = visible_events(calendar).find_by!(id: params[:id], kind: %w[appointment stay_request], original_event_id: nil)
    event.with_lock do
      destination = ::Agenda::Destination.new(event, Current.account_user)
      conversation = destination.find!(params.require(:number))
      destination.link!(conversation) if request.put?
      render json: { name: conversation.contact.name, inbox: conversation.inbox.name, number: conversation.display_id }
    end
  end

  def destroy
    ::Agenda::Calendar.write(Current.account) do |record|
      event = visible_events(record).find(params[:id])
      raise CustomExceptions::Agenda::Unavailable if event.stay_request? || event.completed_at?

      event.destroy!
    end
    head :no_content
  end

  private

  def appointment
    @appointment ||= visible_events(calendar).find_by!(id: params[:id], kind: 'appointment')
  end

  def event_details(event, inventories)
    details = event.details
    details = details.except(:notices, :linked, :deliveries, :review_sent_at) unless ::Agenda.messaging?(Current.account)
    return details unless event.stay_service_id?

    inventory = inventories[event.stay_service_id] ||= ::Agenda::ImportedNights.new(event.stay_service)
    details.merge(import_conflict: inventory.overlaps?(event))
  end

  def requests_for_review
    raise Pundit::NotAuthorizedError unless permitted?('settings_agenda_manage')

    visible_events(calendar).where(kind: 'stay_request')
  end

  def weekly_events
    day = Date.iso8601(params[:date].to_s)
    visible_events(calendar).overlapping(day.in_time_zone(calendar.zone), (day + 7).in_time_zone(calendar.zone))
  end

  def create_appointment(booking, attributes, contact)
    booking.appointment!(staff: Current.account_user, provider: appointment_provider(attributes[:provider_id]), contact: contact).tap do |appointment|
      next unless ::Agenda.messaging?(Current.account)

      ::Agenda::Destination.new(appointment, Current.account_user).automatic_link!(at: appointment.created_at)
    end
  end

  def appointment_provider(id)
    return schedulable_providers.find(id) if id.present? && id != 'any'

    # Agents can only schedule their own calendar.
    Current.account_user unless admin?
  end

  def schedulable_providers
    providers.merge(::Agenda.permitted_members(Current.account))
  end

  def required_permission
    'agenda_manage'
  end

  def visible_events(record)
    return record.events if admin?

    own = record.events.where(account_user: Current.account_user)
    stays = if permitted?('settings_agenda_manage')
              record.events.where.not(stay_service_id: nil)
            else
              record.events.where(reserved_by: Current.account_user)
            end
    own.or(stays)
  end

  def visible_contacts
    account = Current.account
    return account.contacts if admin? || Current.account_user.permissions.include?('contact_manage')

    conversations = Conversations::PermissionFilterService.new(account.conversations, Current.user, account).perform
    account.contacts.where(id: conversations.select(:contact_id))
  end
end
