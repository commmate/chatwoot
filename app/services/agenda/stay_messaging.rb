# Only a previously subscribed, inbound WhatsApp identity can receive generic
# transaction notices. This never links the booking to a management destination.
class Agenda::StayMessaging
  def self.templates(inbox)
    Array(inbox.channel.message_templates).filter_map do |template|
      next unless template['status'].to_s.casecmp?('approved') && template['category'].to_s.casecmp?('utility')

      body = fixed_body(template)
      next unless body

      params = template.slice('name', 'language', 'namespace')
      { key: Digest::SHA256.hexdigest([params.sort, body].to_json), text: body, params: params }
    end
  end

  def self.fixed_body(template)
    components = template['components']
    return unless components&.one? && components.first['type'] == 'BODY'

    body = components.first['text']
    body unless body.blank? || body.match?(%r{\{\{|\[\[|https?://}i)
  end

  def initialize(event)
    @event = event
    @account = event.calendar.account
    @config = event.calendar.stay_messaging
    @contact = event.contact
    return unless event.whatsapp_consent_at && @config['inbox_id']

    @inbox = @account.inboxes.find_by(id: @config['inbox_id'], channel_type: 'Channel::Whatsapp')
    return unless @inbox && @contact && @inbox.channel.account_id == @account.id

    conversations = @account.conversations.where(inbox: @inbox, contact: @contact).limit(2).to_a
    @conversation = conversations.first if conversations.one?
  end

  def recipient_digest
    return unless verified?

    binding = @conversation.contact_inbox
    ids = [@account.id, @inbox.id, @inbox.channel.id, @inbox.channel.phone_number, @contact.id, @contact.phone_number,
           binding.id, binding.source_id, @conversation.id, @config['label_id']]
    Digest::SHA256.hexdigest(ids.to_json)
  end

  def reason(stage)
    return 'email' if @event.guest_phone.blank?
    return 'consent' unless @event.whatsapp_consent_at
    return 'sender' unless sender_available?
    return 'recipient' unless original_recipient?
    return 'subscription' unless subscribed?
    return 'template' unless deliverable?(stage)

    nil
  end

  def build!(notice)
    selected = template(notice.stage) unless @conversation.can_reply?
    locale = @account.locale.to_s.start_with?('pt') ? :pt_BR : :en
    content = selected ? selected[:text] : I18n.t("agenda.stay_#{notice.stage}", locale: locale)
    params = { content: content, private: false, content_attributes: { agenda_stay_notice: notice.id } }
    params[:template_params] = selected[:params].merge(processed_params: {}) if selected
    Messages::MessageBuilder.new(nil, @conversation, params).perform
  end

  def matches?(stage, message)
    unless message.conversation_id == @conversation.id && message.conversation.contact_inbox.source_id == @conversation.contact_inbox.source_id
      return false
    end

    params = message.additional_attributes['template_params']
    return @conversation.can_reply? unless params

    selected = template(stage)
    selected && selected[:text] == message.content && selected[:params] == params.except('processed_params')
  end

  private

  def original_recipient?
    @event.stay_recipient_digest.present? && @event.stay_recipient_digest == recipient_digest
  end

  def deliverable?(stage)
    @conversation.can_reply? || template(stage)
  end

  def sender_available?
    @account.active? && @inbox && @inbox.channel.account_id == @account.id && !@inbox.channel.reauthorization_required?
  end

  def verified?
    return false unless @conversation && matching_contact?
    return false if @conversation.resolved? && !@inbox.allow_messages_after_resolved?

    matching_binding? && @conversation.messages.incoming.exists?(account: @account, inbox: @inbox, sender: @contact)
  end

  def matching_contact?
    @contact.account_id == @account.id && @contact.phone_number == @event.guest_phone && !@contact.blocked?
  end

  def matching_binding?
    binding = @conversation.contact_inbox
    return false unless binding && binding.contact_id == @contact.id && binding.inbox_id == @inbox.id

    binding.source_id == @event.guest_phone.delete_prefix('+')
  end

  def subscribed?
    label = @account.labels.campaign_labels.find_by(id: @config['label_id'])
    label && @contact.labels.exists?(name: label.title)
  end

  def template(stage)
    key = @config[stage]
    self.class.templates(@inbox).find { |item| item[:key] == key } if key.present?
  end
end
