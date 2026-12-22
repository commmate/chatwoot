class Agenda::BookingFilter
  KEYS = %w[agenda_origin agenda_services].freeze

  def initialize(rule)
    @account_id = rule.account_id
    @conditions = rule.conditions.drop(1)
    @filters = @conditions.index_by { |condition| condition['attribute_key'] }
  end

  def valid?
    return false if @conditions.size != @filters.size || (@filters.keys - KEYS).any?
    return false unless @conditions.all? { |condition| valid_condition?(condition) }

    valid_origin? && (!@filters.key?('agenda_services') || available_services?(values('agenda_services')))
  end

  def matches?(event)
    return false if @filters.key?('agenda_origin') && values('agenda_origin') != [event.booking_origin]
    return true unless @filters.key?('agenda_services')

    matches_services?(event)
  end

  private

  def valid_origin?
    !@filters.key?('agenda_origin') || [%w[public], %w[staff]].include?(values('agenda_origin'))
  end

  def matches_services?(event)
    items = event.quote&.fetch('items', nil)
    return false unless items.is_a?(Array) && items.all?(Hash)

    booked = items.pluck('id')
    booked.intersect?(values('agenda_services')) && available_services?(booked)
  end

  def values(key)
    @filters.fetch(key)['values']
  end

  def valid_condition?(condition)
    condition['filter_operator'] == 'equal_to' && [nil, 'and'].include?(condition['query_operator'])
  end

  def available_services?(ids)
    return false unless ids.is_a?(Array) && ids.any? && ids.all?(Integer) && ids.uniq.size == ids.size

    Agenda::Service.joins(:calendar).where(agenda_calendars: { account_id: @account_id }, id: ids).count == ids.size
  end
end
