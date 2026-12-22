class Agenda::Availability
  attr_reader :quote, :providers

  def initialize(calendar, attributes, provider: nil, reservation: nil, include_hidden: reservation.present?)
    @calendar = calendar
    @zone = calendar.zone
    @hours = Agenda::WorkingHours.new(calendar)
    @quote = Agenda::Quote.new(calendar, attributes, include_hidden: include_hidden)
    raise ArgumentError if quote.stay

    @reservation = reservation
    @duration = (reservation ? reservation.quote.fetch('duration') : quote.duration).minutes
    @providers = eligible_providers(quote.services.map(&:id))
    @providers &= [provider.id] if provider
    @automatic_move = reservation && !provider
    restrict_provider!(attributes[:provider_key]) if attributes.key?(:provider_key)
  end

  def preview(start)
    id = provider_at(start)
    member = @calendar.account.account_users.includes(:user).find(id)
    { key: public_key(id), name: member.user.available_name }
  end

  def provider_options
    scheduled = Agenda::Shift.where(account_user_id: @providers).select(:account_user_id)
    @calendar.account.account_users.where(id: scheduled).order(:id).includes(:user).map do |member|
      { key: public_key(member.id), name: member.user.available_name }
    end
  end

  # Only return start times to the browser. Resolve the provider again under lock.
  def week(date)
    days = (date..(date + 6))
    load_schedule(days)
    days.index_with { |day| slots(day).keys.sort.map(&:iso8601) }
  end

  def provider_at(start)
    day = start.in_time_zone(@zone).to_date
    load_schedule(day..day)
    slots(day).fetch(start) { raise CustomExceptions::Agenda::Unavailable }
  end

  private

  # A public choice never exposes an account membership ID or grants access to staff data.
  def public_key(id)
    key = Rails.application.key_generator.generate_key('agenda-provider')
    OpenSSL::HMAC.hexdigest('SHA256', key, "#{@calendar.public_id}/#{id}")
  end

  def restrict_provider!(key)
    return if key == 'any'

    @providers.select! { |id| public_key(id) == key }
    raise CustomExceptions::Agenda::Unavailable if @providers.empty?
  end

  def eligible_providers(ids)
    providers = Agenda::Assignment.where(service_id: ids).group(:account_user_id)
                                  .having('COUNT(*) = ?', ids.size).select(:account_user_id)
    Agenda.permitted_members(@calendar.account).where(id: providers).order(:id).ids
  end

  def load_schedule(days)
    @shifts = Agenda::Shift.where(account_user_id: @providers).order(:account_user_id).group_by(&:weekday)
    events = @calendar.events.where(account_user_id: @providers)
    events = events.where.not(id: @reservation.id) if @reservation
    @busy = events.overlapping(days.first.in_time_zone(@zone), (days.last + 1).in_time_zone(@zone)).group_by(&:account_user_id)
  end

  def slots(day)
    return {} if day < @zone.today

    @shifts.fetch(day.wday, []).each_with_object({}) do |shift, times|
      @hours.intervals(day, shift).each do |start, finish|
        add_slots(times, shift.account_user_id, start, finish)
      end
    end
  end

  def add_slots(times, member_id, start, finish)
    busy = @busy.fetch(member_id, [])
    slot = start.beginning_of_hour
    while slot + @duration <= finish
      times[slot.utc] ||= member_id if eligible_start?(slot, start, busy) && free?(busy, slot, member_id)
      slot += 30.minutes
    end
  end

  # A half-hour start must reopen this provider's availability, never another's.
  def eligible_start?(slot, opening, busy)
    return false if slot < opening
    return true if slot.min.zero?

    slot.min == 30 && (slot == opening || busy.any? { |event| event.ends_at == slot })
  end

  def free?(busy, start, member_id)
    return false if start <= Time.current
    return false if @automatic_move && start == @reservation.starts_at && member_id == @reservation.account_user_id

    finish = start + @duration
    busy.none? { |event| event.starts_at < finish && event.ends_at > start }
  end
end
