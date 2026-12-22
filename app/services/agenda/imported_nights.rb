# iCalendar DATE spans are local nights with an exclusive departure date.
# Use the unit's turnover hours, including checkout later than check-in.
class Agenda::ImportedNights
  def initialize(service, ranges = nil)
    @service = service
    @zone = service.calendar.zone
    @ranges = ranges || Agenda::PropertyCalendar.where(service: service).pluck(:nights).flatten(1).uniq
  end

  def overlaps?(event)
    start = event.starts_at
    finish = event.ends_at
    times(start.in_time_zone(@zone).to_date, finish.in_time_zone(@zone).to_date).any? do |left, right|
      start < right && left < finish
    end
  end

  def times(first, last)
    left = first.iso8601
    right = last.iso8601
    @ranges.filter_map do |arrival, departure|
      next if departure < left || arrival > right

      [boundary(arrival, @service.check_in, 0), boundary(departure, @service.check_out, 1)]
    end
  end

  private

  def boundary(date, clock, fallback_days)
    wall = "#{date} #{clock}"
    instant = @zone.strptime(wall, '%Y-%m-%d %H:%M')
    return instant if instant.strftime('%Y-%m-%d %H:%M') == wall

    # A missing local time during a clock change cannot open another night.
    (Date.iso8601(date) + fallback_days).in_time_zone(@zone)
  end
end
