# One stay service is one independent rental. Inventory is checked in instants,
# while the number of billable nights comes from local calendar dates.
class Agenda::Stay
  attr_reader :service, :arrival, :departure, :starts_at, :ends_at

  def initialize(calendar, service, reservation: nil)
    raise ArgumentError unless service.stay? && service.calendar_id == calendar.id

    @service = service
    @zone = calendar.zone
    @imports = Agenda::ImportedNights.new(service)
    @bookings = calendar.events.where(stay_service_id: service.id)
    @bookings = @bookings.where.not(id: reservation.id) if reservation
  end

  def select!(attributes)
    @arrival = date(attributes[:arrival])
    @departure = date(attributes[:departure])
    raise ArgumentError unless departure > arrival

    @starts_at = local_time(arrival, service.check_in)
    @ends_at = local_time(departure, service.check_out)
    raise ArgumentError unless valid_times?(starts_at, ends_at)
    raise CustomExceptions::Agenda::Unavailable unless available?

    self
  end

  def nights
    (departure - arrival).to_i
  end

  def details
    { arrival: arrival.iso8601, departure: departure.iso8601, nights: nights, check_in: service.check_in, check_out: service.check_out }
  end

  # Return selectable calendar days only. A departure must be reachable without
  # crossing another stay or a manual block, even across calendar pages.
  def dates(attributes, nights: 1)
    first = date(attributes[:date])
    last = first + 41
    from = date(attributes[:arrival]) if attributes[:arrival].present?
    busy = occupied_times(from || first, last + nights + 1)
    first = [first, from + 1].max if from
    (first..last).select do |day|
      free?(from || day, from ? day : day + nights, busy)
    end
  end

  private

  def available?
    starts_at.future? && !@imports.overlaps?(self) && !@bookings.overlapping(starts_at, ends_at).exists?
  end

  def occupied_times(first, last)
    local = @bookings.overlapping(first.in_time_zone(@zone), last.in_time_zone(@zone)).pluck(:starts_at, :ends_at)
    local + @imports.times(first, last)
  end

  def valid_times?(start, finish)
    start && finish && finish > start
  end

  def free?(first, last, busy)
    start = local_time(first, service.check_in)
    finish = local_time(last, service.check_out)
    return false unless valid_times?(start, finish) && start.future?

    busy.none? { |left, right| start < right && left < finish }
  end

  def date(value)
    raise ArgumentError unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value)
  end

  def local_time(day, hour)
    wall = "#{day} #{hour}"
    instant = @zone.strptime(wall, '%Y-%m-%d %H:%M')
    instant if instant&.strftime('%Y-%m-%d %H:%M') == wall
  end
end
