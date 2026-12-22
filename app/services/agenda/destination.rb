class Agenda::Destination
  CHANNELS = %w[Channel::Api Channel::Whatsapp Channel::WebWidget Channel::Email].freeze

  def initialize(event, member)
    @event = event
    @account = event.calendar.account
    @member = member
  end

  # A typed public phone or email is never used for recipient lookup.
  def automatic_link!(at: Time.current)
    return if @event.booking_origin == 'public' || @event.contact_id.blank?

    matches = visible.where(contact_id: @event.contact_id).limit(2).to_a
    link!(matches.first, at: at) if matches.one? && verified?(matches.first)
  end

  def find!(number)
    conversation = visible.find_by!(display_id: Integer(number.to_s, 10))
    raise ArgumentError if @event.contact_id && @event.contact_id != conversation.contact_id
    raise ArgumentError unless verified?(conversation)

    conversation
  end

  def link!(conversation, at: Time.current)
    @event.update!(contact: conversation.contact, conversation: conversation, linked_by: @member,
                   linked_at: at, destination_digest: digest(conversation))
  end

  def skip_reason(rule, due_at)
    recipient_issue(rule.conditions.first['values'].first, due_at)
  end

  def recipient_issue(label_id, due_at)
    conversation = @event.conversation
    return 'unlinked' unless linked_by?(due_at)
    return 'access' unless authorized? && visible.exists?(id: conversation.id)
    return 'changed' unless unchanged?(conversation)
    return 'subscription' unless subscribed_to_label?(label_id, conversation.contact)
    return 'channel' unless reply_allowed?(conversation)

    nil
  end

  def same_recipient?(rule, delivery)
    linked_by?(delivery.due_at) && @event.destination_digest == delivery.recipient_digest && unchanged?(@event.conversation) &&
      subscribed?(rule, @event.conversation.contact)
  end

  private

  def linked_by?(due_at)
    @event.conversation.present? && @event.linked_at && @event.linked_at <= due_at
  end

  def unchanged?(conversation)
    @event.contact_id == conversation.contact_id && verified?(conversation) && @event.destination_digest == digest(conversation)
  end

  def visible
    Conversations::PermissionFilterService.new(@account.conversations, @member.user, @account).perform
  end

  def authorized?
    return false unless @member && @member.account_id == @account.id && Agenda.enabled?(@member)

    return true if @member.administrator? || @event.account_user_id == @member.id

    @event.stay_service_id? && stay_access?
  end

  def stay_access?
    @event.reserved_by_id == @member.id || @member.permissions.include?('settings_agenda_manage')
  end

  def digest(conversation)
    binding = conversation.contact_inbox
    addresses = conversation.contact.values_at(:email, :phone_number)
    addresses << conversation.inbox.channel.webhook_url if conversation.inbox.api?
    Digest::SHA256.hexdigest([conversation.id, binding.id, binding.contact_id, binding.inbox_id, binding.source_id, addresses].to_json)
  end

  def bound_to_account?(conversation)
    binding = conversation.contact_inbox
    return false unless binding && binding.contact_id == conversation.contact_id && binding.inbox_id == conversation.inbox_id

    conversation.contact.account_id == @account.id && conversation.inbox.account_id == @account.id
  end

  def verified?(conversation)
    return false unless bound_to_account?(conversation)
    return false if conversation.contact.blocked?

    return false unless verified_channel?(conversation)

    conversation.messages.incoming.exists?(account_id: @account.id, sender: conversation.contact)
  end

  def verified_channel?(conversation)
    inbox = conversation.inbox
    binding = conversation.contact_inbox
    return binding.hmac_verified? if inbox.api? || inbox.web_widget?
    # Email replies use the current contact address. It must still match the inbound thread.
    return binding.source_id.casecmp?(conversation.contact.email.to_s) if inbox.email?

    inbox.whatsapp?
  end

  def subscribed?(rule, contact)
    subscribed_to_label?(rule.conditions.first['values'].first, contact)
  end

  def subscribed_to_label?(label_id, contact)
    label = @account.labels.campaign_labels.find_by(id: label_id)
    label && contact.labels.exists?(name: label.title)
  end

  def reply_allowed?(conversation)
    inbox = conversation.inbox
    channel = inbox.channel
    return false unless CHANNELS.include?(inbox.channel_type)
    return false if channel.respond_to?(:reauthorization_required?) && channel.reauthorization_required?
    return false if conversation.resolved? && !inbox.allow_messages_after_resolved?

    conversation.can_reply?
  end
end
