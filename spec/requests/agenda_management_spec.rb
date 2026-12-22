require 'rails_helper'

RSpec.describe 'Agenda private management', type: :request do
  include ActiveJob::TestHelper

  let(:account) do
    create(:account, reporting_timezone: 'America/Sao_Paulo').tap do |record|
      record.enable_features!('commmate_agenda', 'commmate_booking_messages')
    end
  end
  let(:calendar) { Agenda::Calendar.create!(account: account, published: true) }
  let(:members) { Array.new(3) { create(:user, :administrator, account: account).account_users.first } }
  let(:one) { calendar.services.create!(name: 'Manicure', duration: 30, price_cents: 3550, account_users: members) }
  let(:two) { calendar.services.create!(name: 'Pedicure', duration: 45, price_cents: 4500, account_users: members.first(2)) }
  let(:coupon) { calendar.coupons.create!(code: 'SUMMER', percentage: 10, usage_limit: 1) }
  let(:client) { create(:contact, :with_email, name: 'CRM only', account: account) }
  let(:channel) { create(:channel_api, account: account, webhook_url: 'https://inbox.example.test/messages') }
  let(:conversation) { create(:conversation, account: account, contact: client, inbox: channel.inbox) }
  let(:start) { Time.utc(2027, 2, 4, 12) }
  let(:rule) do
    label = create(:label, account: account, available_for_campaigns: true)
    client.add_labels([label.title])
    conditions = [
      { attribute_key: 'labels', filter_operator: 'equal_to', values: [label.id], query_operator: 'and' },
      { attribute_key: 'agenda_origin', filter_operator: 'equal_to', values: ['public'], query_operator: 'and' },
      { attribute_key: 'agenda_services', filter_operator: 'equal_to', values: [one.id, two.id] }
    ]
    actions = [{ action_name: 'send_message', action_params: ['Your appointment. [[booking.manage]]'] }]
    create(:automation_rule, account: account, event_name: 'agenda_booking_reminder', execution_delay: 1440,
                             conditions: conditions, actions: actions)
  end
  let(:path) { "/book/#{calendar.public_id}/manage" }
  let(:booking) { calendar.events.sole }
  let(:captured) { [] }

  def booking_params
    { request_id: SecureRandom.uuid, service_ids: [one.id, two.id], duration: 75, subtotal_cents: 8050, total_cents: 7245, currency: 'BRL',
      starts_at: start.iso8601, guest_name: 'Guest name', guest_email: client.email, coupon: coupon.code }
  end

  def link_headers
    { 'X-Booking-Token' => URI.parse(captured.sole.split.last).fragment }
  end

  around do |example|
    with_modified_env FRONTEND_URL: 'http://localhost:36526' do
      travel_to(Time.utc(2027, 2, 1)) { example.run }
    end
  end

  before do
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
    account.enable_features!('automations', 'delayed_automations')
    members.each do |member|
      Agenda::Shift.create!(account_user: member, weekday: start.wday, opens_at: '09:00', closes_at: '16:00')
    end
    conversation.contact_inbox.update!(hmac_verified: true)
    create(:message, account: account, conversation: conversation, sender: client, inbox: channel.inbox)
    rule
    post "/book/#{calendar.public_id}", params: booking_params, as: :json
    Agenda::StayReview.new(booking).decide!(decision: 'confirm', channels_checked: true) if booking.stay_request?
    Agenda::Destination.new(booking, members.first).link!(conversation)
    clear_enqueued_jobs
    allow(SafeFetch).to receive(:fetch) do |_url, **params|
      captured << JSON.parse(params.fetch(:body)).fetch('content')
    end
  end

  context 'with an overnight rental' do
    let(:one) { calendar.services.create!(name: 'Coastal Home', stay: true, max_guests: 4, check_in: '09:00', check_out: '08:00', price_cents: 4025) }

    def booking_params
      super.except(:starts_at, :duration).merge(service_ids: [one.id], guest_count: 2, rate_version: one.rate_version,
                                                nights: 2, check_in: '09:00', check_out: '08:00',
                                                arrival: '2027-02-04', departure: '2027-02-06')
    end

    it 'preserves the original reservation when a new imported night blocks the requested move' do
      dispatch
      get "#{path}/details", headers: link_headers
      move = { operation: 'reschedule', revision: response.parsed_body.fetch('revision'), check_in: '09:00', check_out: '08:00',
               arrival: '2027-02-08', departure: '2027-02-10' }
      Agenda::PropertyCalendar.create!(service: one, provider: 'booking', nights: [%w[2027-02-09 2027-02-11]])
      post path, params: move, headers: link_headers, as: :json
      expect(response).to have_http_status(:conflict)
      expect(booking.reload.quote['arrival']).to eq('2027-02-04')
      expect(booking.change_request).to be_nil
    end

    it 'moves the stay through an authorized reminder without provider choices or repeat redemption' do
      dispatch
      get "#{path}/details", headers: link_headers
      data = response.parsed_body
      one.update!(price_cents: 9999, pricing_mode: 'extra', included_guests: 1, extra_guest_cents: 5000)
      expect(data).to include('guest_count' => 2, 'nights' => 2, 'departure' => '2027-02-06')
      expect(data).not_to have_key('provider')
      move = { operation: 'reschedule', revision: data.fetch('revision'), check_in: '09:00', check_out: '08:00',
               arrival: '2027-02-08', departure: '2027-02-10' }
      post path, params: move.merge(departure: '2027-02-09'), headers: link_headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      post path, params: move, headers: link_headers, as: :json
      expect(response).to have_http_status(:no_content)
      expect(booking.reload.quote['arrival']).to eq('2027-02-04')
      expect(booking.change_request).to be_stay_request
    end

    it 'requires approval for new dates, preserving the original terms and rejecting stale edits' do
      dispatch
      get "#{path}/details", headers: link_headers
      move = { operation: 'reschedule', revision: response.parsed_body.fetch('revision'), check_in: '09:00', check_out: '08:00',
               arrival: '2027-02-08', departure: '2027-02-10' }
      one.update!(price_cents: 9999)
      post path, params: move, headers: link_headers, as: :json
      get "#{path}/details", headers: link_headers
      expect(response.parsed_body.dig('requested_dates', 'arrival')).to eq('2027-02-08')
      post path, params: move, headers: link_headers, as: :json
      expect(response).to have_http_status(:conflict)
      Agenda::StayReview.new(booking.reload.change_request).decide!(decision: 'confirm', channels_checked: true)
      expect(booking.reload.quote).to include('arrival' => '2027-02-08', 'total_cents' => 7245, 'guest_count' => 2, 'nightly_cents' => 4025)
      expect(coupon.reload.uses).to eq(1)
      get "#{path}/details", headers: link_headers
      post path, params: { operation: 'cancel', revision: response.parsed_body.fetch('revision') }, headers: link_headers, as: :json
      expect(calendar.events).to be_empty
    end
  end

  it 'never gives a public input messaging authority or a management URL' do
    expect(response).to have_http_status(:created)
    expect(response.body).not_to include('manage', 'Guest name', 'CRM only', client.email)
    expect(booking.contact_id).to eq(client.id)
    booking.update!(conversation: nil)
    Agenda::Destination.new(booking, members.first).automatic_link!
    expect(booking.reload.conversation_id).to be_nil
  end

  def dispatch
    travel_to(start - 24.hours)
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { Agenda::SweepJob.perform_now } }
    message = conversation.messages.outgoing.sole
    perform_enqueued_jobs(only: WebhookJob) do
      WebhookListener.instance.message_created(Events::Base.new(:'message.created', Time.current, message: message))
    end
  end

  it 'keeps the link out of the stored conversation and renders only once' do
    dispatch
    message = conversation.messages.outgoing.sole
    expect(message.content).to include('[[booking.manage]]')
    expect(message.content).not_to include('/manage#')
    expect(captured.size).to eq(1)
    expect(captured.first.include?('/manage#')).to be(true)
  end

  it 'renders only for a permitted outbound message and returns minimal details with no side effects on preview' do
    dispatch
    get path
    expect(response.body).not_to include('Guest name', 'CRM only')
    get "#{path}/details", headers: link_headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('name' => 'Guest name', 'services' => %w[Manicure Pedicure], 'time_zone' => 'America/Sao_Paulo')
    expect(response.body).not_to include('CRM only', client.email, 'contact_id', 'phone', 'price_cents', 'coupon', 'provider_id')
    expect(response.parsed_body['providers'].pluck('name')).to contain_exactly(members.first.user.available_name, members.second.user.available_name)
    expect(booking.reload.starts_at).to eq(start)
    expect(booking.deliveries.count).to eq(1)
  end

  it 'allows an eligible provider switch at the same time and a later move with original price, duration and coupon' do
    dispatch
    get "#{path}/details", headers: link_headers
    first = response.parsed_body
    key = first['providers'].find { |member| member['name'] == members.second.user.available_name }.fetch('key')
    params = { operation: 'reschedule', revision: first['revision'], provider_key: key, starts_at: start.iso8601 }
    post path, params: params, headers: link_headers, as: :json
    expect(booking.reload.account_user).to eq(members.second)
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:conflict)
    get "#{path}/details", headers: link_headers
    revision = response.parsed_body['revision']
    one.update!(price_cents: 9900, duration: 60)
    get "#{path}/slots", params: { date: start.to_date.iso8601, provider_key: key, revision: revision }, headers: link_headers
    expect(response.parsed_body.values.flatten).to include((start + 15.minutes).iso8601)
    post path, params: params.merge(revision: revision, starts_at: (start + 15.minutes).iso8601), headers: link_headers, as: :json
    expect(response).to have_http_status(:no_content)
    expect(booking.reload.ends_at).to eq(start + 90.minutes)
    expect(booking.quote['total_cents']).to eq(7245)
    expect(coupon.reload.uses).to eq(1)
  end

  it 'keeps the original appointment if the requested provider is busy or no longer qualified' do
    dispatch
    get "#{path}/details", headers: link_headers
    values = response.parsed_body
    key = values['providers'].find { |member| member['name'] == members.second.user.available_name }.fetch('key')
    params = { operation: 'reschedule', revision: values['revision'], provider_key: key, starts_at: start.iso8601 }
    block = calendar.events.create!(account_user: members.second, title: 'Busy', kind: 'event', starts_at: start, ends_at: start + 1.hour)
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:conflict)
    block.destroy!
    two.account_users = [members.first]
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:conflict)
    expect(booking.reload.account_user).to eq(members.first)
  end

  it 'cancels exactly once, invalidates the link and releases the slot' do
    dispatch
    get "#{path}/details", headers: link_headers
    params = { operation: 'cancel', revision: response.parsed_body['revision'] }
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:no_content)
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:not_found)
    expect(calendar.events).to be_empty
    expect(Agenda::Availability.new(calendar, booking_params.except(:coupon), provider: members.first).provider_at(start)).to eq(members.first.id)
  end

  it 'denies absent, guessed, tampered, cross-account, expired and changed-recipient access' do
    dispatch
    [nil, booking.id.to_s, booking.request_id, "#{link_headers.values.first}x"].each do |candidate|
      get "#{path}/details", headers: { 'X-Booking-Token' => candidate.to_s }
      expect(response).to have_http_status(:not_found)
    end
    foreign = Agenda::Calendar.create!(account: create(:account), published: true)
    get "/book/#{foreign.public_id}/manage/details", headers: link_headers
    expect(response).to have_http_status(:not_found)
    travel_to start
    get "#{path}/details", headers: link_headers
    expect(response).to have_http_status(:not_found)
    travel_to(start - 24.hours)
    client.update!(email: 'changed@example.test')
    get "#{path}/details", headers: link_headers
    expect(response).to have_http_status(:not_found)
  end

  it 'requires CAPTCHA for management mutations in production' do
    dispatch
    get "#{path}/details", headers: link_headers
    revision = response.parsed_body['revision']
    allow(Rails.env).to receive(:production?).and_return(true)
    post path, params: { operation: 'cancel', revision: revision }, headers: link_headers, as: :json
    expect(response).to have_http_status(:service_unavailable)
    expect(booking.reload).to be_persisted
  end

  it 'sends once two days before a public booking with either selected service and excludes staff and unrelated services' do
    rule.update!(execution_delay: 2880)
    unrelated = calendar.services.create!(name: 'Other', duration: 60)
    staff = calendar.events.create!(account_user: members.first, title: 'Staff', kind: 'appointment', contact: client,
                                    quote: booking.quote, starts_at: start, ends_at: booking.ends_at)
    wrong = calendar.events.create!(account_user: members.first, title: 'Other', kind: 'appointment', request_id: SecureRandom.uuid, contact: client,
                                    quote: { items: [unrelated.details] }, starts_at: start, ends_at: booking.ends_at)
    [staff, wrong].each { |event| Agenda::Destination.new(event, members.first).link!(conversation) }
    travel_to start - 48.hours - 1.second
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { Agenda::SweepJob.perform_now }
    expect(conversation.messages.outgoing).to be_empty
    travel_to start - 48.hours
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { Agenda::SweepJob.perform_now } }
    expect(booking.deliveries.sole.due_at).to eq(start - 48.hours)
    expect(conversation.messages.outgoing.count).to eq(1)
    expect(staff.deliveries).to be_empty
    expect(wrong.deliveries).to be_empty
  end

  it 'rejects invalid timing, missing service IDs, foreign services and link use outside a public reminder' do
    subscription, origin, services = rule.conditions.map(&:deep_symbolize_keys)
    [nil, 0, -1440, 61, 43_260].each do |minutes|
      expect(rule.reload.update(execution_delay: minutes)).to be(false)
    end
    foreign = Agenda::Calendar.create!(account: create(:account)).services.create!(name: 'Foreign', duration: 30)
    [[], [foreign.id], [one.id, one.id], [one.id.to_s]].each do |ids|
      expect(rule.reload.update(conditions: [subscription, origin, services.merge(values: ids)])).to be(false)
    end
    expect(rule.reload.update(conditions: [subscription])).to be(false)
    expect(rule.reload.update(event_name: 'agenda_booking_follow_up')).to be(false)
    expect(rule.reload.update(conditions: [subscription, origin.merge(values: ['staff']), services])).to be(false)
    two.destroy!
    travel_to(start - 24.hours)
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, (start - 24.hours))
    expect(booking.deliveries).to be_empty
  end

  it 'rechecks the service and start time when a reminder was queued before a change' do
    booking.update!(starts_at: start + 1.hour, ends_at: start + 135.minutes)
    travel_to(start - 24.hours)
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, (start - 24.hours))
    expect(conversation.messages.outgoing).to be_empty
    travel_to (start - 24.hours) + 1.hour
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { Agenda::SweepJob.perform_now }
    expect(booking.deliveries.sole.due_at).to eq((start - 24.hours) + 1.hour)
  end

  it 'reevaluates subscription at actual delivery' do
    travel_to(start - 24.hours)
    Agenda::DeliveryJob.perform_now(booking.id, rule.id, (start - 24.hours))
    client.update_labels([])
    message = conversation.messages.outgoing.sole
    perform_enqueued_jobs(only: WebhookJob) do
      WebhookListener.instance.message_created(Events::Base.new(:'message.created', Time.current, message: message))
    end
    expect(captured).to be_empty
    expect(booking.deliveries.sole.management_nonce).to be_nil
  end

  context 'with a native WhatsApp conversation' do
    let(:channel) do
      stub_request(:post, 'https://waba.360dialog.io/v1/configs/webhook')
      create(:channel_whatsapp, account: account, sync_templates: false)
    end

    it 'expands only the final authorized provider body and never stores the bearer URL' do
      travel_to(start - 24.hours)
      create(:message, account: account, conversation: conversation, sender: client, inbox: channel.inbox)
      Agenda::DeliveryJob.perform_now(booking.id, rule.id, (start - 24.hours))
      message = conversation.messages.outgoing.sole
      service = Whatsapp::SendOnWhatsappService.new(message: message)
      allow(service).to receive(:channel).and_return(channel)
      allow(channel).to receive(:send_message) do |destination, body|
        expect(destination).to eq(conversation.contact_inbox.source_id)
        captured << body.outgoing_content
        'synthetic-message-id'
      end
      2.times { service.perform }
      expect(captured.size).to eq(1)
      expect(captured.first.include?('/manage#')).to be(true)
      expect(message.reload.content).not_to include('/manage#')
    end
  end

  context 'with simultaneous changes on committed connections' do
    self.use_transactional_tests = false

    after do
      users = account.users.to_a
      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
        account.contacts.destroy_all
        account.destroy!
        users.each(&:destroy!)
      end
    end

    it 'accepts only one of a cancellation and reschedule based on the same revision' do
      dispatch
      get "#{path}/details", headers: link_headers
      details = response.parsed_body
      params = { revision: details['revision'], provider_key: details['provider_key'], starts_at: (start + 1.hour).iso8601 }
      ready = Queue.new
      gate = Queue.new
      requests = %w[cancel reschedule].map do |operation|
        Thread.new do
          session = ActionDispatch::Integration::Session.new(Rails.application)
          ready << true
          gate.pop
          session.post(path, params: params.merge(operation: operation), headers: link_headers, as: :json)
          session.response.status
        end
      end
      requests.each { ready.pop }
      gate.close
      codes = requests.map(&:value)
      expect(codes.count(204)).to eq(1)
      expect(codes - [204, 404, 409]).to be_empty
      expect(coupon.reload.uses).to eq(1)
    end
  end

  it 'resolves the private preview and prevents a switch to another provider on a stale choice' do
    dispatch
    get "#{path}/details", headers: link_headers
    params = { provider_key: 'any', starts_at: start.iso8601, revision: response.parsed_body['revision'] }
    get "#{path}/slots", params: params, headers: link_headers
    match = response.parsed_body
    expect(match.keys).to contain_exactly('name', 'key')
    expect(match['name']).to eq(members.second.user.available_name)
    expect(booking.reload.account_user).to eq(members.first)
    calendar.update!(business_hours: [])
    post path, params: params.merge(provider_key: match['key'], operation: 'reschedule'), headers: link_headers, as: :json
    expect(response).to have_http_status(:conflict)
    expect(booking.reload.account_user).to eq(members.first)
  end

  it 'reschedules to anyone available, excluding the current provider at the same time, preserving all booked items' do
    dispatch
    get "#{path}/details", headers: link_headers
    params = { operation: 'reschedule', provider_key: 'any', starts_at: start.iso8601, revision: response.parsed_body['revision'] }
    original_quote = booking.quote
    post path, params: params, headers: link_headers, as: :json
    expect(response).to have_http_status(:no_content)
    expect(booking.reload.account_user).to eq(members.second)
    expect(booking.quote).to eq(original_quote)
    expect(coupon.reload.uses).to eq(1)
  end

  it 'supports a created notification only for a verified public destination already linked at confirmation' do
    rule.update!(event_name: 'agenda_booking_created', execution_delay: nil)
    perform_enqueued_jobs(only: Agenda::DeliveryJob) { 2.times { Agenda::SweepJob.perform_now } }
    message = conversation.messages.outgoing.sole
    perform_enqueued_jobs(only: WebhookJob) do
      WebhookListener.instance.message_created(Events::Base.new(:'message.created', Time.current, message: message))
    end
    expect(captured.sole.include?('/manage#')).to be(true)
    expect(booking.deliveries.sole.due_at).to eq(booking.created_at)
  end
end
