# Rental feeds are full snapshots of all-day VEVENTs. Refuse unsupported
# semantics rather than silently turning a partial parse into cancellations.
class Agenda::PropertySnapshot
  INVALID_FIELDS = %w[BEGIN END RRULE RDATE EXDATE EXRULE RECURRENCE-ID DURATION].freeze
  FIELDS = %w[DTSTART DTEND STATUS TRANSP UID].freeze
  MAX_EVENTS = 2000

  def self.parse(body)
    raise ArgumentError unless body.bytesize.between?(1, Agenda::PropertySource::MAX_BYTES)

    new.parse(body)
  end

  def parse(body)
    lines = calendar_lines(body)
    @events = {}
    lines.each { |line| process(line) }
    raise ArgumentError if @event || !@version

    @events.values.compact.uniq.sort
  end

  private

  def calendar_lines(body)
    content = body.dup.force_encoding('UTF-8')
    raise ArgumentError unless content.valid_encoding? && content.exclude?("\0")

    lines = content.delete_prefix("\uFEFF").gsub(/\r?\n[ \t]/, '').split(/\r?\n/).reject(&:empty?)
    raise ArgumentError unless lines.shift == 'BEGIN:VCALENDAR' && lines.pop == 'END:VCALENDAR'

    lines
  end

  def process(line)
    name, value = line.split(':', 2)
    raise ArgumentError unless value && name.match?(/\A[a-zA-Z0-9-]+(?:;.+)?\z/)

    case name.upcase
    when 'BEGIN'
      begin_event(value)
    when 'END'
      finish_event(value)
    else
      property(name.upcase, value)
    end
  end

  def begin_event(value)
    raise ArgumentError if @event || value != 'VEVENT' || @events.size >= MAX_EVENTS

    @event = {}
  end

  def finish_event(value)
    raise ArgumentError unless @event && value == 'VEVENT'

    record_event
    @event = nil
  end

  def property(name, value)
    key, params = name.split(';', 2)
    raise ArgumentError if INVALID_FIELDS.include?(key)

    return calendar_field(key, value) unless @event
    return unless FIELDS.include?(key)

    raise ArgumentError if @event.key?(key) || (params && params != 'VALUE=DATE')

    @event[key] = value
  end

  def calendar_field(key, value)
    raise ArgumentError if FIELDS.include?(key) || (key == 'METHOD' && value != 'PUBLISH')
    return unless key == 'VERSION'

    raise ArgumentError if @version || value != '2.0'

    @version = true
  end

  def record_event
    uid = @event['UID']
    raise ArgumentError if uid.blank?

    range = dates unless ignored?
    raise ArgumentError if @events.key?(uid) && @events[uid] != range

    @events[uid] = range
  end

  def ignored?
    @event['STATUS'].to_s.casecmp?('CANCELLED') || @event['TRANSP'].to_s.casecmp?('TRANSPARENT')
  end

  def dates
    first, last = @event.values_at('DTSTART', 'DTEND').map do |date|
      raise ArgumentError unless date&.match?(/\A\d{8}\z/)

      Date.strptime(date, '%Y%m%d').iso8601
    end
    raise ArgumentError unless last > first && first > '0000-12-31'

    [first, last]
  end
end
