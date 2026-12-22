class WebhookJob < ApplicationJob
  queue_as :medium
  #  There are 3 types of webhooks, account, inbox and agent_bot
  def perform(url, payload, webhook_type = :account_webhook, secret: nil, delivery_id: nil)
    if webhook_type == :api_inbox_webhook && payload[:content].to_s.include?(Agenda::ManagementLink::PLACEHOLDER) &&
       payload.dig(:content_attributes, 'automation_rule_id')
      payload = Agenda::ManagementMessage.webhook(payload, url, secret)
      return unless payload
    end

    Webhooks::Trigger.execute(url, payload, webhook_type, secret: secret, delivery_id: delivery_id)
  end
end
