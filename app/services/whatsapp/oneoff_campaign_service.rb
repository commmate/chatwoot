class Whatsapp::OneoffCampaignService
  pattr_initialize [:campaign!]

  BATCH_SIZE = 100

  def perform
    validate_campaign!
    Campaigns::SendWhatsappBatchJob.perform_later(campaign)
  end

  def perform_batch(cursor)
    audience = audience_contacts
    @report = initialize_delivery_report(audience)
    contacts = audience.where(Contact.arel_table[:id].gt(cursor)).order(:id).limit(BATCH_SIZE).to_a
    process_contacts(contacts)
    return contacts.last.id if contacts.size == BATCH_SIZE

    finalize_delivery_report
    nil
  end

  private

  attr_reader :report

  delegate :inbox, to: :campaign
  delegate :channel, to: :inbox

  def validate_campaign_type!
    raise "Invalid campaign #{campaign.id}" unless whatsapp_campaign? && campaign.one_off?
  end

  def whatsapp_campaign?
    campaign.inbox.inbox_type == 'Whatsapp'
  end

  def validate_campaign_status!
    raise 'Completed Campaign' if campaign.completed?
  end

  def validate_provider!
    raise 'WhatsApp Cloud provider required' unless whatsapp_cloud_channel?
  end

  def validate_feature_flag!
    raise 'WhatsApp campaigns feature not enabled' unless campaign.account.feature_enabled?(:campaigns)
  end

  def validate_campaign!
    validate_campaign_type!
    validate_campaign_status!
    validate_provider!
    validate_feature_flag!
  end

  def initialize_delivery_report(audience)
    campaign.delivery_report || campaign.create_delivery_report!(
      provider: channel.provider, status: 'running', total: audience.count, started_at: campaign.started_at || Time.current
    )
  end

  def finalize_delivery_report
    report.with_lock do
      report.total = report.succeeded + report.failed
      report.finalize!
    end
  end

  def extract_audience_labels
    audience_label_ids = campaign.audience.select { |audience| audience['type'] == 'Label' }.pluck('id')
    campaign.account.labels.where(id: audience_label_ids).pluck(:title)
  end

  def process_contact(contact)
    recipient, template, reason = prepare_template(contact)
    if reason
      report.record_whatsapp_result!(contact: contact, error: { message: reason })
      return
    end

    source_id, error = send_whatsapp_template_message(recipient, template)
    report.record_whatsapp_result!(contact: contact, source_id: source_id, error: error)
  end

  def prepare_template(contact)
    recipient, error = campaign_destination(contact)
    if error
      Rails.logger.warn "Skipping campaign recipient contact_id=#{contact.id}: #{error}"
      return [nil, nil, error]
    end

    if campaign.template_params.blank?
      Rails.logger.error "Skipping contact #{contact.name} - no template_params found for WhatsApp campaign"
      return [nil, nil, 'Template parameters are missing']
    end

    params = process_liquid_template_params(contact)
    return [nil, nil, 'Template parameters could not be resolved'] if params.nil?

    error = Whatsapp::AuthenticationTemplateGuard.new(channel: channel, recipient: recipient, template_params: params).error
    return [nil, nil, error] if error

    build_template_info(recipient, params)
  end

  def build_template_info(recipient, params)
    name, namespace, lang_code, parameters = Whatsapp::TemplateProcessorService.new(channel: channel, template_params: params).call
    return [nil, nil, 'Template name could not be resolved'] if name.blank?

    [recipient, { name: name, namespace: namespace, lang_code: lang_code, parameters: parameters }, nil]
  rescue StandardError => e
    Rails.logger.error "Failed to process WhatsApp campaign template for campaign #{campaign.id}: #{e.message}"
    [nil, nil, 'Template processing failed']
  end

  def audience_contacts
    campaign.account.contacts.tagged_with(extract_audience_labels, any: true)
  end

  def process_contacts(contacts)
    # A provider ID records a submission even when a later webhook reports a delivery failure.
    submitted_contact_ids = report.message_mappings.where(contact_id: contacts.map(&:id))
                                  .where.not(whatsapp_message_id: nil).pluck(:contact_id).to_set
    contacts.each do |contact|
      process_contact(contact) unless submitted_contact_ids.include?(contact.id)
    end
  end

  def process_liquid_template_params(contact)
    liquid_processor = Whatsapp::LiquidTemplateProcessorService.new(campaign: campaign, contact: contact)
    processed_template_params = liquid_processor.process_template_params(campaign.template_params)

    Rails.logger.info "Skipping contact #{contact.name} - liquid variables resolved to blank values" if processed_template_params.nil?

    processed_template_params
  rescue StandardError => e
    Rails.logger.error "Failed to process liquid template params for contact #{contact.name}: #{e.message}"
    nil
  end

  def send_whatsapp_template_message(recipient, template)
    yield if block_given?

    source_id = channel.send_template(recipient, template, nil)
    return [source_id, nil] if source_id.present?

    [nil, channel.last_provider_error || { message: 'WhatsApp provider did not return a message id' }]
  rescue StandardError => e
    Rails.logger.error "Failed to send WhatsApp template message to #{recipient}: #{e.message}"
    Rails.logger.error "Backtrace: #{e.backtrace.first(5).join('\n')}"
    [nil, { message: e.message }]
  end

  def campaign_destination(contact)
    return [contact.phone_number, nil] if contact.phone_number.present?

    bsuid_contact_inboxes = bsuid_contact_inboxes_for(contact)
    return [nil, 'Phone number and BSUID are missing'] if bsuid_contact_inboxes.empty?

    bsuid_recipient = preferred_bsuid_recipient(bsuid_contact_inboxes)
    return [bsuid_recipient, nil] if bsuid_recipient.present?

    [nil, 'Multiple WhatsApp identities found; refusing to choose a destination']
  end

  def bsuid_contact_inboxes_for(contact)
    contact.contact_inboxes.where(inbox_id: inbox.id).select do |contact_inbox|
      bsuid_source_id?(contact_inbox.source_id)
    end
  end

  def preferred_bsuid_recipient(contact_inboxes)
    return contact_inboxes.first.source_id.delete_prefix('whatsapp:') if contact_inboxes.one?
  end

  def bsuid_source_id?(source_id)
    source_id.to_s.delete_prefix('whatsapp:').match?(RegexHelper::WHATSAPP_BSUID_REGEX)
  end

  def whatsapp_cloud_channel?
    channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'
  end
end

Whatsapp::OneoffCampaignService.prepend_mod_with('Whatsapp::OneoffCampaignService')
