require 'rails_helper'

RSpec.describe Agenda::SweepJob do
  include ActiveJob::TestHelper

  let(:account) do
    create(:account, reporting_timezone: 'America/Sao_Paulo').tap do |record|
      record.enable_features!('commmate_agenda', 'commmate_booking_messages')
    end
  end
  let(:agent) { create(:user, :administrator, account: account).account_users.first }
  let(:calendar) { Agenda::Calendar.create!(account: account) }
  let(:label) { create(:label, account: account, available_for_campaigns: true) }
  let(:contact) { create(:contact, :with_email, account: account) }
  let(:inbox) { create(:channel_api, account: account, webhook_url: nil).inbox }
  let(:conversation) { create(:conversation, account: account, contact: contact, inbox: inbox) }
  let(:start) { Time.utc(2027, 2, 2, 15) }
  let(:booking) do
    calendar.events.create!(kind: 'appointment', title: 'Introductory call', account_user: agent, contact: contact,
                            starts_at: start, ends_at: start + 30.minutes)
  end
  let(:criteria) { [{ attribute_key: 'labels', filter_operator: 'equal_to', values: [label.id] }] }
  let(:actions) { [{ action_name: 'send_message', action_params: ['Local recording'] }] }
  let!(:rule) { create(:automation_rule, account: account, event_name: 'agenda_booking_start', conditions: criteria, actions: actions) }

  around do |example|
    travel_to(Time.utc(2027, 2, 1)) { example.run }
  end

  before do
    account.enable_features!('automations', 'delayed_automations')
    conversation.contact_inbox.update!(hmac_verified: true)
    create(:message, account: account, conversation: conversation, sender: contact, inbox: inbox)
    contact.add_labels([label.title])
    Agenda::Destination.new(booking, agent).automatic_link!
    clear_enqueued_jobs
  end

  it 'automatically links an existing verified conversation and refuses ambiguous matches' do
    expect(booking.conversation_id).to eq(conversation.id)
    create(:conversation, account: account, contact: contact, inbox: inbox)
    booking.update!(conversation: nil)
    Agenda::Destination.new(booking, agent).automatic_link!
    expect(booking.conversation).to be_nil
  end

  it 'records a single outgoing message per start, end and delayed end even on duplicate sweeps and retries' do
    finish = booking.ends_at
    ending = create(:automation_rule, account: account, event_name: 'agenda_booking_end', conditions: criteria, actions: actions)
    delayed = create(:automation_rule, account: account, event_name: 'agenda_booking_follow_up', conditions: criteria, actions: actions,
                                       execution_delay: 2880)
    [start, finish, finish + 2.days].each_with_index do |instant, index|
      travel_to instant - 1.second
      perform_enqueued_jobs(only: Agenda::DeliveryJob) { described_class.perform_now }
      expect(conversation.messages.outgoing.count).to eq(index)
      travel_to instant
      perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { described_class.perform_now } }
      expect(conversation.messages.outgoing.count).to eq(index + 1)
    end
    Agenda::DeliveryJob.perform_now(booking.id, delayed.id, finish + 2.days)
    expect(booking.deliveries.order(:due_at).pluck(:automation_rule_id)).to eq([rule.id, ending.id, delayed.id])
    expect(conversation.messages.outgoing.pluck(:content)).to eq(['Local recording'] * 3)
  end

  it 'rolls back the message if the receipt fails, then succeeds on retry' do
    travel_to start
    allow(AutomationRules::ActionService).to receive(:new).and_wrap_original do |original, *args|
      service = original.call(*args)
      allow(service).to receive(:perform_message!).and_wrap_original do |create_message|
        create_message.call
        raise ActiveRecord::Deadlocked
      end
      service
    end
    expect { Agenda::DeliveryJob.perform_now(booking.id, rule.id, start) }.to raise_error(ActiveRecord::Deadlocked)
    expect(conversation.messages.outgoing).to be_empty
    allow(AutomationRules::ActionService).to receive(:new).and_call_original
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(conversation.messages.outgoing.count).to eq(1)
  end

  it 'drops stale jobs after moving the booking and uses its new time' do
    booking.update!(starts_at: start + 1.hour, ends_at: start + 90.minutes)
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(booking.deliveries).to be_empty
    travel_to start + 1.hour
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { described_class.perform_now }
    expect(booking.deliveries.sole.due_at).to eq(start + 1.hour)
  end

  it 'does nothing for disabled rules or cancelled appointments' do
    rule.update!(active: false)
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    rule.update!(active: true)
    booking.destroy!
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'skips an unsubscribed contact' do
    contact.update_labels([])
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(booking.deliveries.sole.skip_reason).to eq('subscription')
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'does not infer a public recipient from a matching address' do
    guest = calendar.events.create!(kind: 'appointment', title: 'Guest', account_user: agent, guest_email: contact.email,
                                    starts_at: start, ends_at: start + 30.minutes)
    Agenda::Destination.new(guest, agent).automatic_link!
    travel_to start
    Agenda::DeliveryJob.perform_now(guest.id, rule.id, start)
    expect(guest.deliveries.sole.skip_reason).to eq('unlinked')
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'rejects a rule from a different account even at the exact booking time' do
    other = create(:account)
    other.enable_features!('commmate_agenda', 'commmate_booking_messages')
    other.enable_features!('automations')
    foreign_label = create(:label, account: other, available_for_campaigns: true)
    conditions = [{ attribute_key: 'labels', filter_operator: 'equal_to', values: [foreign_label.id] }]
    foreign = create(:automation_rule, account: other, event_name: rule.event_name, conditions: conditions, actions: actions)
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, foreign.id, start)
    expect(booking.deliveries).to be_empty
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'refuses a changed binding after the appointment was linked' do
    conversation.contact_inbox.update!(source_id: 'replacement')
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(booking.deliveries.sole.skip_reason).to eq('changed')
    expect(conversation.messages.outgoing).to be_empty
  end

  context 'with an email inbox' do
    let(:inbox) { create(:channel_email, account: account).inbox }
    let(:conversation) do
      binding = create(:contact_inbox, contact: contact, inbox: inbox, source_id: contact.email)
      create(:conversation, account: account, contact: contact, inbox: inbox, contact_inbox: binding)
    end

    it 'never redirects a scheduled reply to a replacement contact email' do
      expect(booking.conversation_id).to eq(conversation.id)
      contact.update!(email: 'replacement@example.test')
      travel_to start
      Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
      expect(booking.deliveries.sole.skip_reason).to eq('changed')
      expect(conversation.messages.outgoing).to be_empty
    end
  end

  it 'anchors stay messages to confirmation, local check-in and checkout without assigning staff capacity' do
    listing = calendar.services.create!(name: 'Coast', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00')
    filters = [*criteria, { attribute_key: 'agenda_services', filter_operator: 'equal_to', values: [listing.id] }]
    filters.first[:query_operator] = 'and'
    rule.update!(conditions: filters)
    created = create(:automation_rule, account: account, event_name: 'agenda_booking_created', conditions: filters, actions: actions)
    ending = create(:automation_rule, account: account, event_name: 'agenda_booking_end', conditions: filters, actions: actions)
    travel 1.minute
    values = { guest_count: 2, rate_version: listing.rate_version,
               arrival: '2027-02-04', departure: '2027-02-06', nights: 2, check_in: '15:00', check_out: '11:00', service_ids: [listing.id],
               subtotal_cents: 0, total_cents: 0, currency: 'BRL' }
    stay = calendar.with_lock do
      event = Agenda::Booking.new(calendar, values).appointment!(staff: agent, contact: contact)
      Agenda::Destination.new(event, agent).automatic_link!(at: event.created_at)
      event
    end
    perform_enqueued_jobs(only: Agenda::DeliveryJob)
    expect(stay.deliveries.pluck(:automation_rule_id)).to eq([created.id])
    travel_to(Time.utc(2027, 2, 4, 18))
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { described_class.perform_now } }
    expect(stay.deliveries.order(:due_at).pluck(:automation_rule_id)).to eq([created.id, rule.id])
    travel_to(Time.utc(2027, 2, 6, 14))
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { described_class.perform_now } }
    expect(stay.deliveries.order(:due_at).pluck(:automation_rule_id)).to eq([created.id, rule.id, ending.id])
    expect(conversation.messages.outgoing.count).to eq(3)
  end

  it 'requires a valid subscription, a single send_message action, and the right timing' do
    expect(rule.update(conditions: [])).to be(false)
    expect(rule.reload.update(actions: [{ action_name: 'add_label', action_params: ['tag'] }])).to be(false)
    expect(rule.reload.update(execution_delay: 30)).to be(false)
    expect(rule.reload.update(event_name: 'agenda_booking_follow_up')).to be(false)
  end

  it 'checks the reply window after the booking was scheduled' do
    inbox.channel.update!(additional_attributes: { agent_reply_time_window: 1 })
    travel_to start
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, start)
    expect(booking.deliveries.sole.skip_reason).to eq('channel')
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'dispatches Booking created after commit once without waiting for the appointment and never on reschedule' do
    travel 1.minute
    rule.update!(event_name: 'agenda_booking_created')
    travel 1.second
    newly_booked = nil
    calendar.with_lock do
      newly_booked = calendar.events.create!(account_user: agent, kind: 'appointment', title: 'Test', starts_at: start, ends_at: start+30.minutes,
                                             contact: contact)
      Agenda::Destination.new(newly_booked, agent).automatic_link!(at: newly_booked.created_at)
      expect(enqueued_jobs.pluck(:job)).not_to include(Agenda::DeliveryJob)
    end
    expect(enqueued_jobs.pluck(:job)).to include(Agenda::DeliveryJob)
    perform_enqueued_jobs(only: Agenda::DeliveryJob)
    newly_booked.update!(starts_at: start+1.hour, ends_at: start+90.minutes)
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { described_class.perform_now } }
    Agenda::DeliveryJob.perform_now(newly_booked.id, rule.id, newly_booked.created_at)
    expect(newly_booked.deliveries.sole.due_at).to eq(newly_booked.created_at)
    expect(booking.deliveries).to be_empty
    expect(conversation.messages.outgoing.count).to eq(1)
  end

  it 'never enqueues a rolled back reservation, ordinary event or unconfirmed quote and skips an unverified public booking' do
    travel 1.minute
    rule.update!(event_name: 'agenda_booking_created')
    data={ account_user: agent, title: 'Test', starts_at: start, ends_at: start+30.minutes }
    calendar.events.create!(data.merge(kind: 'event'))
    Agenda::Event.transaction(requires_new: true) do
      calendar.events.create!(data.merge(kind: 'appointment'))
      raise ActiveRecord::Rollback
    end
    expect(enqueued_jobs.pluck(:job)).not_to include(Agenda::DeliveryJob)
    event = calendar.events.create!(data.merge(kind: 'appointment', request_id: SecureRandom.uuid, contact: contact))
    perform_enqueued_jobs(only: Agenda::DeliveryJob)
    expect(event.deliveries.sole.skip_reason).to eq('unlinked')
    expect(conversation.messages.outgoing).to be_empty
  end
end
