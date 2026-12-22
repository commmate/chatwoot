class Agenda::WorkingHours
  CLOCK = /\A(?:[01]\d|2[0-3]):[0-5]\d\z/

  def self.validate!(rows)
    raise ArgumentError unless rows.is_a?(Array)

    last = {}
    rows.map do |row|
      weekday, opens, closes = parse!(row)
      raise ArgumentError unless opens < closes && (!last[weekday.to_i] || last[weekday.to_i] < opens)

      last[weekday.to_i] = closes
      { weekday: weekday.to_i, opens_at: opens, closes_at: closes }
    end
  end

  def self.parse!(row)
    raise ArgumentError unless row.is_a?(ActionController::Parameters)

    weekday, opens, closes = row.values_at(:weekday, :opens_at, :closes_at)
    raise ArgumentError unless weekday.to_s.match?(/\A[0-6]\z/) && CLOCK.match?(opens.to_s) && CLOCK.match?(closes.to_s)

    [weekday, opens, closes]
  end

  def self.replace!(member, rows)
    Agenda::Shift.where(account_user: member).delete_all
    rows.each { |row| Agenda::Shift.create!(row.merge(account_user: member)) }
  end

  def initialize(calendar)
    @business = calendar.business_hours&.group_by { |hours| hours.fetch('weekday') }
    @zone = calendar.zone
  end

  def intervals(day, shift)
    return [times(day, shift.opens_at, shift.closes_at)].compact unless @business

    @business.fetch(day.wday, []).filter_map do |hours|
      first = [shift.opens_at, hours.fetch('opens_at')].max
      last = [shift.closes_at, hours.fetch('closes_at')].min
      times(day, first, last) if first < last
    end
  end

  private

  def times(day, first, last)
    start = @zone.parse("#{day} #{first}")
    finish = @zone.parse("#{day} #{last}")
    [start, finish] if start.strftime('%H:%M') == first && finish.strftime('%H:%M') == last
  end
end
