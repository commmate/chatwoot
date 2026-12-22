# Holds use the same inventory as stays. All decisions run inside Calendar.write.
class Agenda::StayReview
  def initialize(event)
    @event = event
    @calendar = event.calendar
  end

  def submit!(consent)
    @event.whatsapp_consent_at = Time.current if consent == true && @event.guest_phone.present? && Agenda.messaging?(@calendar.account)
    @event.kind = 'stay_request'
    @event.stay_recipient_digest = Agenda::StayMessaging.new(@event).recipient_digest if @event.whatsapp_consent_at
    @event.save!
    Agenda::StayNotice.record!(@event, 'receipt', @event.request_id)
    @event
  end

  def propose!(stay)
    raise CustomExceptions::Agenda::Unavailable if @event.change_request

    proposal = @event.dup
    proposal.assign_attributes(original_event: @event, request_id: SecureRandom.uuid, kind: 'stay_request', confirmed_at: nil,
                               quote: @event.quote.merge(stay.details.stringify_keys), starts_at: stay.starts_at, ends_at: stay.ends_at)
    proposal.save!
    @event.update!(updated_at: Time.current)
    Agenda::StayNotice.record!(proposal, 'receipt', proposal.request_id)
  end

  def decide!(attributes)
    raise CustomExceptions::Agenda::Unavailable unless @event.stay_request?

    return decline! if attributes[:decision] == 'decline'
    raise ArgumentError unless attributes[:decision] == 'confirm' && attributes[:channels_checked] == true

    check_hold!
    reservation = @event.original_event_id ? apply_change! : confirm!
    Agenda::StayNotice.record!(reservation, 'confirmation', @event.request_id) unless private_confirmation?(reservation)
    reservation
  end

  private

  # If the host verified a matching conversation before approval, prefer the
  # booking rule. Never also issue the generic WhatsApp confirmation.
  def private_confirmation?(reservation)
    return false if @event.original_event_id || !reservation.linked_at || !Agenda::ManagementLink.supported?(reservation)

    destination = Agenda::Destination.new(reservation, reservation.linked_by)
    @calendar.account.automation_rules.active.where(event_name: Agenda::RuleValidator::CREATED).any? do |rule|
      automation = Agenda::Automation.new(rule)
      automation.confirmation_link? && automation.applicable?(reservation,
                                                              reservation.booked_at) && !destination.skip_reason(rule, reservation.booked_at)
    end
  end

  def check_hold!
    raise CustomExceptions::Agenda::Unavailable if Agenda::ImportedNights.new(@event.stay_service).overlaps?(@event)

    others = @calendar.events.where(stay_service_id: @event.stay_service_id).where.not(id: [@event.id, @event.original_event_id].compact)
    raise CustomExceptions::Agenda::Unavailable if !@event.starts_at.future? || others.overlapping(@event.starts_at, @event.ends_at).exists?
  end

  def confirm!
    redeem! if @event.quote['coupon']
    @event.update!(kind: 'appointment', confirmed_at: Time.current)
    @event
  end

  def redeem!
    coupon = @calendar.coupons.lock.find_by(code: @event.quote['coupon'], active: true)
    raise CustomExceptions::Agenda::InvalidCoupon unless coupon && coupon.uses < coupon.usage_limit && coupon.percentage == @event.quote['percentage']

    coupon.redeem!
  end

  def original
    @calendar.events.lock.find_by!(id: @event.original_event_id, stay_service_id: @event.stay_service_id, kind: 'appointment')
  end

  def decline!
    original.update!(updated_at: Time.current) if @event.original_event_id
    @event.destroy!
    nil
  end

  def apply_change!
    reservation = original
    raise CustomExceptions::Agenda::Unavailable unless reservation.starts_at.future?

    reservation.update!(starts_at: @event.starts_at, ends_at: @event.ends_at, quote: @event.quote)
    @event.destroy!
    reservation
  end
end
