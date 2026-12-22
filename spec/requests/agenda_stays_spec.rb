require 'rails_helper'

RSpec.describe 'Agenda overnight reservations', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let!(:calendar) { Agenda::Calendar.create!(account: account, published: true, time_zone: 'America/New_York') }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:auth) { admin.create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:url) { "/book/#{calendar.public_id}" }
  let(:listing) { { name: 'Seaview', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00', price_cents: 25_005 } }
  let(:unit) { calendar.services.create!(listing) }
  let(:params) do
    { arrival: '2027-03-13', departure: '2027-03-15', check_in: '15:00', check_out: '11:00', nights: 2, currency: 'BRL',
      service_ids: [unit.id], guest_count: 2, rate_version: unit.rate_version,
      subtotal_cents: 50_010, total_cents: 50_010, guest_name: 'Visitor',
      guest_email: 'stay@example.test', request_id: SecureRandom.uuid }
  end

  around { |example| travel_to(Time.utc(2027, 2, 1)) { example.run } }

  before do
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
  end

  it 'shows pending requests across weeks only to authorized hosts in the same account' do
    post url, params: params, as: :json
    member = agent.account_users.first
    member.update!(access_permissions: ['agenda_manage'])
    get "#{path}/events", params: { pending: true }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    member.update!(access_permissions: %w[agenda_manage settings_agenda_manage])
    get "#{path}/events", params: { pending: true }, headers: agent.create_new_auth_token
    expect(response.parsed_body.sole).to include('kind' => 'stay_request', 'guest_name' => 'Visitor')
    get "#{path}/calendar", headers: auth
    expect(response.parsed_body['pending_count']).to eq(1)
    other = create(:user, :administrator, account: create(:account))
    post "#{path}/events/#{calendar.events.sole.id}/review", params: { decision: 'decline' }, headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(calendar.events.sole).to be_stay_request
  end

  it 'holds public nights, restricts decisions and releases declined nights without duplicate requests' do
    post url, params: params, as: :json
    event = calendar.events.sole
    expect(event.stay_notices.sole.skip_reason).to eq('email')
    post url, params: params.merge(request_id: SecureRandom.uuid), as: :json
    expect(response).to have_http_status(:conflict)
    review = "#{path}/events/#{event.id}/review"
    post review, params: { decision: 'confirm' }, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    agent.account_users.first.update!(access_permissions: ['agenda_manage'])
    post review, params: { decision: 'decline' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(event.reload).to be_stay_request
  end

  it 'releases declined nights but prevents replaying a declined request' do
    post url, params: params, as: :json
    review = "#{path}/events/#{calendar.events.sole.id}/review"
    post review, params: { decision: 'decline' }, headers: auth, as: :json
    expect(calendar.events).to be_empty
    post url, params: params, as: :json
    expect(response).to have_http_status(:conflict)
    post url, params: params.merge(request_id: SecureRandom.uuid), as: :json
    expect(response).to have_http_status(:created)
    expect(account.contacts.count).to eq(1)
  end

  it 'only starts booking automations after approval and retains the agreed amounts' do
    account.enable_features!('automations')
    label = create(:label, account: account, available_for_campaigns: true)
    rule = create(:automation_rule, account: account, event_name: 'agenda_booking_created',
                                    conditions: [{ attribute_key: 'labels', filter_operator: 'equal_to', values: [label.id] }],
                                    actions: [{ action_name: 'send_message', action_params: ['Confirmed'] }])
    expect { post url, params: params, as: :json }.not_to have_enqueued_job(Agenda::DeliveryJob)
    expect(Agenda::Automation.new(rule).due_events).to be_empty
    unit.update!(price_cents: 90_000)
    travel 2.hours
    event = calendar.events.sole
    expect do
      post "#{path}/events/#{event.id}/review", params: { decision: 'confirm', channels_checked: true }, headers: auth, as: :json
    end.to have_enqueued_job(Agenda::DeliveryJob).once
    expect(event.reload.quote['total_cents']).to eq(50_010)
    expect(Agenda::Automation.new(rule).due_events).to contain_exactly(event)
  end

  describe 'maximum guests' do
    it 'hides incomplete legacy stays even if previously published' do
      unit.update_column(:max_guests, nil) # rubocop:disable Rails/SkipsModelValidations -- simulate a row from before capacity was required
      expect(calendar.public_services).to be_empty
      expect(calendar.bookable_services).to be_empty
      get "#{url}/nights", params: { service_id: unit.id, date: '2027-03-01' }
      expect(response).to have_http_status(:not_found)
      post url, params: params, as: :json
      expect(response).to have_http_status(:not_found)
    end

    it 'lets a Manage Agenda delegate complete a draft and edit capacity' do
      agent.account_users.first.update!(access_permissions: ['settings_agenda_manage'])
      headers = agent.create_new_auth_token
      unit.update!(active: false, max_guests: nil)
      post "#{path}/services", params: listing.merge(name: 'Garden', max_guests: 1), headers: headers, as: :json
      expect(response).to have_http_status(:created)
      garden = calendar.services.find_by!(name: 'Garden')
      expect(garden.max_guests).to eq(1)
      patch "#{path}/services/#{unit.id}", params: { max_guests: 4, active: true }, headers: headers, as: :json
      expect(unit.reload.max_guests).to eq(4)
      get url
      catalog = JSON.parse(Nokogiri::HTML(response.body).at_css('#app')['data-calendar'])
      expect(catalog.fetch('services').pluck('name', 'max_guests')).to contain_exactly(['Garden', 1], ['Seaview', 4])
    end

    it 'requires capacity before publishing a draft' do
      headers = auth
      patch "#{path}/services/#{unit.id}", params: { max_guests: nil }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch "#{path}/services/#{unit.id}", params: { max_guests: nil, active: false }, headers: headers, as: :json
      expect(unit.reload.max_guests).to be_nil
      expect(calendar.bookable_services).not_to include(unit)
      patch "#{path}/services/#{unit.id}", params: { active: true }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects invalid values without truncating or changing the listing' do
      unit.update!(max_guests: 3)
      [0, -1, 2.5, '1.9', 'several', '4 guests', 2_147_483_648, [2], false].each do |value|
        patch "#{path}/services/#{unit.id}", params: { max_guests: value }, headers: auth, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(unit.reload.max_guests).to eq(3)
    end

    it 'keeps capacity off appointments and rejects other accounts and insufficient grants' do
      appointment = calendar.services.create!(name: 'Call', duration: 30)
      expect(appointment.details).not_to have_key('max_guests')
      patch "#{path}/services/#{appointment.id}", params: { max_guests: 2 }, headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      agent.account_users.first.update!(access_permissions: %w[agenda_manage settings_agents_manage])
      patch "#{path}/services/#{unit.id}", params: { max_guests: 2 }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      foreign = Agenda::Calendar.create!(account: create(:account)).services.create!(listing)
      patch "#{path}/services/#{foreign.id}", params: { max_guests: 2 }, headers: auth, as: :json
      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.max_guests).to eq(4)
    end

    it 'keeps flat rates unchanged and stores the explicit party size' do
      unit.update!(max_guests: 4)
      post "#{url}/quote", params: params.merge(max_guests: 99), as: :json
      expect(response.parsed_body.dig('items', 0, 'max_guests')).to eq(4)
      post url, params: params, as: :json
      expect(response).to have_http_status(:created)
      expect(response.parsed_body['total_cents']).to eq(50_010)
      expect(calendar.events.sole.quote).to include('guest_count' => 2, 'nightly_cents' => 25_005)
      expect(calendar.events.sole.quote.dig('items', 0, 'max_guests')).to eq(4)
    end
  end

  it 'uses an independent service, excludes provider assignments and enforces permissions' do
    post "#{path}/services", params: listing, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/services", params: listing, headers: auth, as: :json
    expect(response).to have_http_status(:created)
    listing_id = calendar.services.sole.id
    put "#{path}/agents/#{agent.id}/services", params: { service_ids: [listing_id] }, headers: auth, as: :json
    expect(response).to have_http_status(:not_found)
    expect(calendar.bookable_services.ids).to eq([listing_id])
    patch "#{path}/services/#{listing_id}", params: { check_in: '27:91' }, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'books calendar nights over spring DST with exact nightly pricing, a coupon, and no staff capacity' do
    coupon = calendar.coupons.create!(code: 'NIGHT', percentage: 15, usage_limit: 1)
    post "#{url}/quote", params: params.merge(coupon: coupon.code), as: :json
    expect(response.parsed_body).to include('nights' => 2, 'total_cents' => 42_508, 'discount_cents' => 7502)
    expect(coupon.reload.uses).to eq(0)
    post url, params: params.merge(coupon: coupon.code, total_cents: 42_508), as: :json
    expect(response).to have_http_status(:created)
    event = calendar.events.sole
    expect(event).to have_attributes(account_user_id: nil, stay_service_id: unit.id, contact_id: account.contacts.sole.id,
                                     starts_at: Time.utc(2027, 3, 13, 20), ends_at: Time.utc(2027, 3, 15, 15))
    expect(response.body).not_to include('Visitor', 'contact', 'provider', 'manage')
    expect(response.parsed_body['status']).to eq('pending')
    expect(coupon.reload.uses).to eq(0)
  end

  it 'redeems a held discount only upon approval' do
    coupon = calendar.coupons.create!(code: 'NIGHT', percentage: 15, usage_limit: 1)
    post url, params: params.merge(coupon: coupon.code, total_cents: 42_508), as: :json
    event = calendar.events.sole
    expect(event).to be_stay_request
    post "#{path}/events/#{event.id}/review", params: { decision: 'confirm', channels_checked: true }, headers: auth, as: :json
    expect(response).to have_http_status(:no_content)
    expect(event.reload.kind).to eq('appointment')
    expect(coupon.reload.uses).to eq(1)
  end

  it 'handles a single fall DST night, unspecified price and no coupon' do
    unit.update!(price_cents: nil)
    post url, params: params.merge(arrival: '2027-11-06', departure: '2027-11-07', nights: 1, subtotal_cents: 0, total_cents: 0), as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.sole).to have_attributes(starts_at: Time.utc(2027, 11, 6, 19), ends_at: Time.utc(2027, 11, 7, 16))
    expect(response.parsed_body.dig('items', 0, 'price_cents')).to be_nil
  end

  it 'rechecks turnover, protects the full range and permits a different property simultaneously' do
    post url, params: params, as: :json
    get "#{url}/nights", params: { service_id: unit.id, date: '2027-03-01' }
    expect(response.parsed_body).to include('2027-03-12', '2027-03-15')
    expect(response.parsed_body).not_to include('2027-03-13', '2027-03-14')
    get "#{url}/nights", params: { service_id: unit.id, date: '2027-03-01', arrival: '2027-03-10' }
    expect(response.parsed_body.last).to eq('2027-03-13')
    post url, params: params.merge(arrival: '2027-03-10', departure: '2027-03-19', request_id: SecureRandom.uuid), as: :json
    expect(response).to have_http_status(:conflict)
    other = calendar.services.create!(listing.merge(name: 'Garden'))
    post url, params: params.merge(service_ids: [other.id], rate_version: other.rate_version, request_id: SecureRandom.uuid), as: :json
    expect(response).to have_http_status(:created)
    unit.update!(check_in: '10:00')
    get "#{url}/nights", params: { service_id: unit.id, date: '2027-03-01' }
    expect(response.parsed_body).not_to include('2027-03-15')
  end

  it 'rejects past, malformed and reversed dates, incorrect totals, missing or mixed units without creating contacts' do
    other = calendar.services.create!(listing.merge(name: 'Garden'))
    [{ arrival: '2027-02-31' }, { departure: '2027-03-13' }, { departure: '2027-03-12' }, { arrival: nil },
     { service_ids: [unit.id, other.id] }].each do |change|
      post url, params: params.merge(change), as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(account.contacts.count).to eq(0)
  end

  it 'rejects stale times, price or length even when the client submits the booking directly' do
    [{ total_cents: 1 }, { arrival: '2026-12-20' }, { nights: 1 }, { check_in: '12:00' }].each do |change|
      post url, params: params.merge(change), as: :json
      expect(response).to have_http_status(:conflict)
    end
    expect(account.contacts.count).to eq(0)
    expect(calendar.events.count).to eq(0)
  end

  it 'scopes listing availability and bookings to the published account' do
    foreign = Agenda::Calendar.create!(account: create(:account)).services.create!(listing)
    get "#{url}/nights", params: { service_id: foreign.id, date: '2027-03-01' }
    expect(response).to have_http_status(:not_found)
    post url, params: params.merge(service_ids: [foreign.id]), as: :json
    expect(response).to have_http_status(:not_found)
    calendar.update!(published: false)
    get "#{url}/nights", params: { service_id: unit.id, date: '2027-03-01' }
    expect(response).to have_http_status(:not_found)
  end

  it 'blocks a date range internally, frees it on removal and keeps stays out of personal calendar feeds' do
    post "#{path}/events", params: params.except(:guest_count, :rate_version).merge(kind: 'block'), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    block = calendar.events.sole
    expect(block).to have_attributes(kind: 'block', account_user_id: nil, contact: nil)
    post url, params: params, as: :json
    expect(response).to have_http_status(:conflict)
    delete "#{path}/events/#{block.id}", headers: auth
    post "#{path}/events", params: params.merge(kind: 'appointment'), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.sole.booking_origin).to eq('staff')
    expect(Agenda::PersonalCalendar.new(admin.account_users.first).appointments).to be_empty
    delete "#{path}/services/#{unit.id}", headers: auth
    expect(response).to have_http_status(:conflict)
  end
end
