class Agenda::StayNotice < ApplicationRecord
  belongs_to :event, class_name: 'Agenda::Event', optional: true
  belongs_to :calendar, class_name: 'Agenda::Calendar'
  belongs_to :message, optional: true

  after_create_commit -> { Agenda::StayNoticeJob.perform_later(id) }, unless: :skip_reason

  def self.record!(event, stage, request_id)
    return unless Agenda.messaging?(event.calendar.account)

    create!(event: event, calendar: event.calendar, stage: stage, request_id: request_id,
            skip_reason: Agenda::StayMessaging.new(event).reason(stage))
  end

  def details
    { stage: stage, state: skip_reason || delivery_state }
  end

  def prepare!
    return if skip_reason || message_id || claimed_at

    sender = current_sender
    return unless sender

    outgoing = sender.build!(self)
    update!(message: outgoing, payload_digest: digest(outgoing))
  end

  # Recheck immediately at the provider boundary. An uncertain result must
  # be reconciled in the inbox, never retried automatically.
  def self.claim!(message)
    notice = find_by(message_id: message.id)
    return false unless notice

    notice.with_lock { notice.claim!(message) }
  end

  def claim!(outgoing)
    return false if claimed_at || skip_reason

    sender = current_sender
    return false unless sender
    return skip!('changed') unless payload_digest == digest(outgoing) && sender.matches?(stage, outgoing)

    update!(claimed_at: Time.current)
  end

  private

  def current_sender
    return skip!('sender') unless Agenda.messaging?(calendar.account)
    return skip!('changed') unless event && event.calendar_id == calendar_id && event.stay_request? == (stage == 'receipt') && event.starts_at.future?

    sender = Agenda::StayMessaging.new(event)
    reason = sender.reason(stage)
    reason ? skip!(reason) : sender
  end

  def skip!(reason)
    message.update!(status: :failed) if message && message.source_id.blank?
    update!(skip_reason: reason)
    false
  end

  def digest(outgoing)
    Digest::SHA256.hexdigest([outgoing.account_id, outgoing.inbox_id, outgoing.conversation_id, outgoing.content,
                              outgoing.additional_attributes['template_params']&.sort].to_json)
  end

  def delivery_state
    return 'failed' if message&.failed?
    return 'sent' if message&.source_id.present?

    claimed_at ? 'unknown' : 'queued'
  end
end
