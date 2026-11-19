module Enterprise::Whatsapp::OneoffCampaignService
  def perform_batch(cursor)
    next_cursor = super(campaign.whatsapp_cursor || cursor)
    if next_cursor && campaign.whatsapp_cursor.present?
      campaign.with_lock do
        campaign.update!(whatsapp_cursor: next_cursor) if !campaign.completed? && next_cursor > campaign.whatsapp_cursor
      end
    end
    next_cursor
  end

  private

  def process_contacts(contacts)
    contacts.each do |contact|
      recipient = recipient_for(contact)
      unless recipient.previously_new_record?
        record_interrupted_recipient(recipient) if recipient.queued? && recipient.error_message.blank?
        next
      end

      campaign.update!(updated_at: Time.current) if campaign.whatsapp_cursor.present?
      process_recipient(recipient)
    end
  end

  def recipient_for(contact)
    campaign.campaign_recipients.find_or_create_by!(contact: contact) do |recipient|
      recipient.account = campaign.account
      recipient.inbox = campaign.inbox
      # The unique recipient insert is the send claim, committed before contacting WhatsApp.
      recipient.send_attempted_at = Time.current
    end
  end

  def record_interrupted_recipient(recipient)
    error = 'Send outcome unknown after interruption; review before retrying'
    report.record_whatsapp_result!(contact: recipient.contact, error: { message: error }) do
      recipient.update!(error_message: error)
    end
  end

  def process_recipient(recipient)
    contact = recipient.contact
    destination, template, reason = prepare_template(contact)
    if reason
      report.record_whatsapp_result!(contact: contact, error: { message: reason }) { recipient.mark_skipped!(reason) }
      return
    end

    recipient.update!(message_content: rendered_message_content(contact))
    source_id, error = send_whatsapp_template_message(destination, template) do
      save_recipient_destination(recipient, destination)
    end
    report.record_whatsapp_result!(contact: contact, source_id: source_id, error: error) do
      source_id.present? ? recipient.mark_sent!(source_id) : recipient.mark_failed!(error)
    end
  end

  def rendered_message_content(contact)
    Liquid::CampaignTemplateService.new(campaign: campaign, contact: contact).call(campaign.message)
  end

  def save_recipient_destination(recipient, destination)
    source_id = destination.delete_prefix('+')
    normalized_source_id = Whatsapp::PhoneNumberNormalizationService.new(inbox).normalize_and_find_contact_by_provider(source_id, :cloud)
    contact_inbox = recipient.contact.contact_inboxes.find_by(inbox: inbox, source_id: normalized_source_id)
    contact_inbox ||= recipient.contact.contact_inboxes.create_or_find_by!(inbox: inbox, source_id: source_id)
    recipient.update!(contact_inbox: contact_inbox)
  end
end
