class Agenda::ManagementMessage
  # Neither the stored message nor a queued webhook contains a usable link.
  # Only the recipient's signed inbox webhook receives the expanded text.
  def self.webhook(payload, url, secret)
    data = payload.with_indifferent_access
    return payload unless data[:event] == 'message_created' && data[:message_type] == 'outgoing'

    message = Message.find_by(id: data[:id])
    return unless matching_message?(message, data) && matching_endpoint?(message.inbox.channel, url, secret)

    content = new(message).render(data[:content])
    data.merge(content: content) if content
  end

  def self.matching_message?(message, data)
    message&.inbox&.api? && data.dig(:conversation, :id) == message.conversation.display_id && data[:content] == message.webhook_content
  end

  def self.matching_endpoint?(channel, url, secret)
    url == channel.webhook_url && secret.present? && secret == channel.secret
  end

  def initialize(message)
    @message = message
  end

  def render(content)
    delivery = Agenda::Delivery.find_by(message_id: @message.id)
    return unless delivery

    delivery.event.with_lock do
      delivery.lock!
      next if delivery.management_nonce? || delivery.skip_reason
      next unless matches?(@message.reload, delivery)

      url = Agenda::ManagementLink.new(delivery).issue
      unless url
        delivery.update!(skip_reason: 'changed')
        next
      end
      content.gsub(Agenda::ManagementLink::PLACEHOLDER) { url }
    end
  end

  private

  def matches?(message, delivery)
    event = delivery.event
    message.outgoing? && !message.private? && message.account_id == event.calendar.account_id &&
      message.conversation_id == event.conversation_id && message.inbox_id == event.conversation&.inbox_id &&
      message.content_attributes['automation_rule_id'] == delivery.automation_rule_id
  end
end
