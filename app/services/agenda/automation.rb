class Agenda::Automation
  WINDOW = 1.hour
  ANCHORS = {
    Agenda::RuleValidator::CREATED => :booked_at,
    'agenda_booking_start' => :starts_at,
    'agenda_booking_reminder' => :starts_at,
    'agenda_booking_end' => :ends_at,
    'agenda_booking_follow_up' => :ends_at
  }.freeze

  def initialize(rule)
    @rule = rule
    @account = rule.account
    @filter = Agenda::BookingFilter.new(rule)
    @anchor = ANCHORS[rule.event_name]
    minutes = rule.execution_delay.to_i
    @delay = (rule.event_name == 'agenda_booking_reminder' ? -minutes : minutes).minutes
  end

  def due_events
    return Agenda::Event.none unless enabled?

    from = [WINDOW.ago, @rule.updated_at].max - @delay
    candidates = pending_events
    period = from..(Time.current - @delay)
    return candidates.where(agenda_events: { @anchor => period }) unless @anchor == :booked_at

    booked = 'COALESCE(agenda_events.confirmed_at, agenda_events.created_at)'
    if confirmation_link?
      candidates = candidates.where.not(linked_at: nil).where("#{booked} >= ?", @rule.updated_at)
      booked = "GREATEST(#{booked}, agenda_events.linked_at)"
    end
    candidates.where("#{booked} BETWEEN ? AND ?", period.begin, period.end)
  end

  def matches?(event)
    @filter.matches?(event)
  end

  def confirmation_link?
    @anchor == :booked_at && Agenda::ManagementLink.for_rule?(@rule)
  end

  def due_at(event)
    return [event.booked_at, event.linked_at].compact.max if confirmation_link?

    event.public_send(@anchor) + @delay
  end

  def applicable?(event, expected_at)
    enabled? && event.calendar.account_id == @account.id && event.kind == 'appointment' && due_now?(event, expected_at) && matches?(event)
  end

  # The caller holds locks on this rule and booking. Persist the outgoing Message
  # and receipt together so a failed transaction can be retried by the next sweep.
  def execute(event, expected_at)
    return unless applicable?(event, expected_at)

    delivery = event.deliveries.find_by(automation_rule: @rule)
    return unless can_send?(event, delivery)

    reason = Agenda::Destination.new(event, event.linked_by).skip_reason(@rule, expected_at)
    reason ||= 'channel' if Agenda::ManagementLink.for_rule?(@rule) && !Agenda::ManagementLink.supported?(event)
    delivery ||= event.deliveries.build(automation_rule: @rule)
    delivery.assign_attributes(due_at: expected_at, skip_reason: reason, recipient_digest: event.destination_digest)
    delivery.message = create_message(event.conversation) unless reason
    delivery.save!
  end

  private

  def pending_events
    completed = Agenda::Delivery.where(automation_rule: @rule)
    completed = completed.where("skip_reason IS DISTINCT FROM 'unlinked'") if confirmation_link?
    Agenda::Event.joins(:calendar).where(agenda_calendars: { account_id: @account.id },
                                         kind: 'appointment').where.not(id: completed.select(:event_id))
  end

  def can_send?(event, delivery)
    return false if delivery && !(confirmation_link? && delivery.skip_reason == 'unlinked' && event.linked_at)

    !(confirmation_link? && event.stay_notices.exists?(stage: 'confirmation', skip_reason: nil))
  end

  def due_now?(event, expected_at)
    # A verified destination can release the original confirmation, never a later rule or a completed booking.
    return false if confirmation_link? && (@rule.updated_at > event.booked_at || event.completed_at? || !event.starts_at.future?)

    earliest = [WINDOW.ago, @rule.updated_at, event.booked_at].max
    due_at(event) == expected_at && expected_at.between?(earliest, Time.current)
  end

  def enabled?
    return false unless @rule.active? && Agenda::RuleValidator::EVENTS.include?(@rule.event_name)
    return false unless account_enabled? && !@rule.reauthorization_required?

    Agenda::RuleValidator.valid_timing?(@rule) && @filter.valid?
  end

  def account_enabled?
    Agenda.messaging?(@account) && @account.feature_enabled?('automations') &&
      (@rule.execution_delay.nil? || @account.feature_enabled?('delayed_automations'))
  end

  def create_message(conversation)
    AutomationRules::ActionService.new(@rule, @account, conversation).perform_message!
  end
end
