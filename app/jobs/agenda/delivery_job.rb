class Agenda::DeliveryJob < ApplicationJob
  queue_as :medium

  def perform(event_id, rule_id, expected_at)
    Agenda::Event.transaction do
      event = Agenda::Event.lock.find_by(id: event_id)
      rule = AutomationRule.lock.find_by(id: rule_id)
      Agenda::Automation.new(rule).execute(event, expected_at) if event && rule
    end
  ensure
    Current.reset
  end
end
