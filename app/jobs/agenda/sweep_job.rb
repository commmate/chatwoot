class Agenda::SweepJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    AutomationRule.active.where(event_name: Agenda::RuleValidator::EVENTS).find_each do |rule|
      automation = Agenda::Automation.new(rule)
      automation.due_events.find_each do |event|
        next unless automation.matches?(event)

        Agenda::DeliveryJob.perform_later(event.id, rule.id, automation.due_at(event))
      end
    end
  end
end
