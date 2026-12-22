class Agenda::Delivery < ApplicationRecord
  belongs_to :event, class_name: 'Agenda::Event'
  belongs_to :automation_rule
  belongs_to :message, optional: true

  def details
    { trigger: automation_rule.event_name, rule: automation_rule.name, due_at: due_at, reason: skip_reason }
  end
end
