class Agenda::Booking
  def initialize(calendar, attributes)
    @calendar = calendar
    @attributes = attributes
  end

  # Call inside Calendar.write or with_lock so the check and insert are atomic.
  def appointment!(provider: nil, contact: nil, staff: false)
    return reserve_stay!(staff, contact) if @attributes.key?(:arrival) || @attributes.key?(:departure)

    timed_appointment!(provider, contact, staff)
  end

  def timed_appointment!(provider, contact, staff)
    start = Time.rfc3339(@attributes[:starts_at].to_s).utc
    availability = Agenda::Availability.new(@calendar, @attributes, include_hidden: staff.present?, provider: provider)
    quote = availability.quote
    quote.verify!(@attributes)
    provider_id = availability.provider_at(start)
    details = staff ? { contact: contact, location: @attributes[:location] } : guest_details
    event = @calendar.events.create!(details.merge(kind: 'appointment', account_user_id: provider_id,
                                                   quote: quote.details, title: quote.services.map(&:name).join(' + '),
                                                   starts_at: start, ends_at: start + quote.duration.minutes))
    quote.coupon&.redeem!
    event
  end

  def event!(provider:, contact:)
    raise ArgumentError unless %w[event meeting].include?(@attributes[:kind])

    start = local_start

    minutes = Integer(@attributes[:duration].to_s, 10)
    raise ArgumentError unless minutes.between?(1, 1440)

    finish = start + minutes.minutes
    raise CustomExceptions::Agenda::Unavailable if @calendar.events.where(account_user: provider).overlapping(start, finish).exists?

    @calendar.events.create!(@attributes.slice(:kind, :title, :location).merge(account_user: provider, contact: contact,
                                                                               starts_at: start, ends_at: finish))
  end

  private

  def reserve_stay!(staff, contact)
    return block_stay!(staff) if staff && @attributes[:kind] == 'block'

    quote = Agenda::Quote.new(@calendar, @attributes, include_hidden: staff.present?)
    stay = quote.stay
    raise ArgumentError unless stay

    quote.verify!(@attributes)
    fields = { stay_service: stay.service, title: stay.service.name, starts_at: stay.starts_at, ends_at: stay.ends_at }

    guest = staff ? { reserved_by: staff, contact: contact } : guest_details
    event = @calendar.events.build(fields.merge(guest).merge(kind: 'appointment', quote: quote.details))
    return Agenda::StayReview.new(event).submit!(@attributes[:whatsapp_consent]) unless staff

    event.save!
    quote.coupon&.redeem!
    event
  end

  def block_stay!(staff)
    ids = @attributes[:service_ids]
    raise ArgumentError unless ids.is_a?(Array) && ids.one?

    service = @calendar.bookable_services.find(ids.first)
    stay = Agenda::Stay.new(@calendar, service).select!(@attributes)
    raise CustomExceptions::Agenda::Unavailable unless stay.details.all? { |key, value| @attributes[key].to_s == value.to_s }

    @calendar.events.create!(kind: 'block', reserved_by: staff, stay_service: service, title: service.name,
                             starts_at: stay.starts_at, ends_at: stay.ends_at, quote: stay.details)
  end

  def local_start
    local = @attributes[:starts_at].to_s
    start = @calendar.zone.strptime(local, '%Y-%m-%dT%H:%M')
    # Reject skipped wall-clock times at daylight saving transitions.
    raise ArgumentError unless start&.strftime('%Y-%m-%dT%H:%M') == local

    start
  end

  def guest_details
    request_id = @attributes[:request_id].to_s
    raise ArgumentError unless request_id.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i)
    raise CustomExceptions::Agenda::Unavailable if @calendar.events.exists?(request_id: request_id)

    raise CustomExceptions::Agenda::Unavailable if Agenda::StayNotice.exists?(calendar: @calendar, request_id: request_id)

    Agenda::GuestContact.new(@calendar.account, @attributes).attributes.merge(request_id: request_id)
  end
end
