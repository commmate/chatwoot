class Agenda::ManagementLink
  PLACEHOLDER = '[[booking.manage]]'.freeze
  LIFETIME = 30.days

  def self.for_rule?(rule)
    rule.actions.first&.dig('action_params', 0).to_s.include?(PLACEHOLDER)
  end

  def self.supported?(event)
    inbox = event.conversation&.inbox
    return false unless inbox && event.booking_origin == 'public' && event.calendar.published? && event.starts_at.future?

    inbox.whatsapp? || signed_inbox?(inbox)
  end

  def self.signed_inbox?(inbox)
    inbox.api? && inbox.channel.webhook_url.present? && inbox.channel.secret.present?
  end

  def self.verifier
    Rails.application.message_verifier('commmate-agenda-management')
  end

  def self.resolve!(calendar, token)
    raise ActiveRecord::RecordNotFound unless token.present? && token.bytesize <= 1024

    nonce = verifier.verified(token, purpose: calendar.public_id)
    raise ActiveRecord::RecordNotFound if nonce.blank?

    delivery = Agenda::Delivery.joins(:event).where(agenda_events: { calendar_id: calendar.id }).find_by!(management_nonce: nonce)
    link = new(delivery)
    raise ActiveRecord::RecordNotFound unless link.current?

    delivery.event
  end

  def initialize(delivery)
    @delivery = delivery
    @event = delivery.event
    @rule = delivery.automation_rule
    @calendar = @event.calendar
    @destination = Agenda::Destination.new(@event, @event.linked_by)
  end

  def current?
    return false unless upcoming_public_booking? && active_rule?

    @delivery.message_id.present? && @delivery.skip_reason.nil? && @destination.same_recipient?(@rule, @delivery)
  end

  # Only called at the provider boundary. Persist a random lookup value, never the bearer link.
  def issue
    return unless current? && deliverable?

    @delivery.update!(management_nonce: SecureRandom.urlsafe_base64(32))
    signed = self.class.verifier.generate(@delivery.management_nonce, purpose: @calendar.public_id, expires_at: @delivery.due_at + LIFETIME)
    slug = @calendar.booking_links.find_by(current: true)&.slug || @calendar.public_id
    path = Rails.application.routes.url_helpers.agenda_manage_path(slug)
    "#{ENV.fetch('FRONTEND_URL').delete_suffix('/')}#{path}##{signed}"
  end

  private

  def upcoming_public_booking?
    !@event.completed_at? && @event.kind == 'appointment' && @event.starts_at.future? && @event.booking_origin == 'public'
  end

  def active_rule?
    Agenda.messaging?(@calendar.account) && @rule.active? && @rule.account_id == @calendar.account_id && @rule.updated_at <= @delivery.due_at
  end

  def deliverable?
    return false unless Agenda::Automation.new(@rule).applicable?(@event, @delivery.due_at)
    return false if @destination.skip_reason(@rule, @delivery.due_at)

    self.class.supported?(@event) && self.class.for_rule?(@rule)
  end
end
