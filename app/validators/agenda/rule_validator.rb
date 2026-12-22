class Agenda::RuleValidator < ActiveModel::Validator
  TIMED_EVENTS = %w[agenda_booking_reminder agenda_booking_follow_up].freeze
  CREATED = 'agenda_booking_created'.freeze
  LINK_EVENTS = [CREATED, 'agenda_booking_reminder'].freeze
  EVENTS = [CREATED, 'agenda_booking_start', 'agenda_booking_end', *TIMED_EVENTS].freeze
  HOUR_MINUTES = 60

  def self.valid_timing?(rule)
    minutes = rule.execution_delay
    return minutes.nil? unless TIMED_EVENTS.include?(rule.event_name)
    return false unless AutomationRule::EXECUTION_DELAY_RANGE.cover?(minutes)

    rule.event_name != 'agenda_booking_reminder' || (minutes % HOUR_MINUTES).zero?
  end

  def validate(rule)
    return unless EVENTS.include?(rule.event_name)

    rule.errors.add(:event_name, :invalid) unless Agenda.messaging?(rule.account)
    rule.errors.add(:execution_delay, :invalid) unless self.class.valid_timing?(rule)
    validate_message(rule)
  end

  private

  def validate_message(rule)
    rule.errors.add(:conditions, :invalid) unless valid_subscription?(rule) && Agenda::BookingFilter.new(rule).valid?
    rule.errors.add(:actions, :invalid) unless valid_message?(rule.actions) && valid_link?(rule)
  end

  def valid_link?(rule)
    return true unless Agenda::ManagementLink.for_rule?(rule)

    LINK_EVENTS.include?(rule.event_name) && rule.conditions.any? do |condition|
      condition['attribute_key'] == 'agenda_origin' && condition['values'] == ['public']
    end
  end

  def valid_subscription?(rule)
    condition = rule.conditions.first
    return false unless condition && [nil, 'and'].include?(condition['query_operator'])
    return false unless condition.values_at('attribute_key', 'filter_operator') == %w[labels equal_to]

    ids = condition['values']
    return false unless single_label?(ids)

    !rule.active? || rule.account.labels.campaign_labels.exists?(id: ids.first)
  end

  def single_label?(ids)
    ids.is_a?(Array) && ids.size == 1 && ids.first.is_a?(Integer)
  end

  def valid_message?(actions)
    return false unless actions.one? && actions.first['action_name'] == 'send_message'

    messages = actions.first['action_params']
    messages.is_a?(Array) && messages.size == 1 && messages.first.is_a?(String) && messages.first.present?
  end
end
