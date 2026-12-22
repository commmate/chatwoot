require 'rails_helper'

RSpec.describe 'Personal Agenda calendar', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:user) { create(:user, account: account) }
  let(:member) { user.account_users.first }
  let(:other) { create(:user, :administrator, account: account).account_users.first }
  let(:calendar) { Agenda::Calendar.create!(account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda/subscription" }
  let(:auth) { user.create_new_auth_token }
  let(:booking) do
    calendar.events.create!(account_user: member, kind: 'appointment', title: 'Secret service', guest_name: 'Sensitive name',
                            starts_at: Time.utc(2027, 3, 14, 6, 30), ends_at: Time.utc(2027, 3, 14, 7, 30))
  end

  before do
    member.update!(access_permissions: ['settings_agenda_manage'])
    store = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| store.increment(*args, **options) }
  end

  it 'restricts all actions to the signed-in membership with Manage Agenda' do
    get path
    expect(response).to have_http_status(:unauthorized)
    [[], ['settings_agents_manage'], ['agenda_manage']].each do |grants|
      member.update!(access_permissions: grants)
      get path, headers: auth
      expect(response).to have_http_status(:unauthorized)
      put path, headers: auth
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/link", headers: auth
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/google", headers: auth
      expect(response).to have_http_status(:unauthorized)
      delete "#{path}/disconnect", headers: auth
      expect(response).to have_http_status(:unauthorized)
    end
    expect(Agenda::Subscription.count).to eq(0)
  end

  it 'issues only a personal link, checks tenant scope, filters logs and never exposes the URL in status' do
    put path, params: { account_user_id: other.id }, headers: auth
    expect(response.parsed_body).to include('enabled' => true)
    expect(response.body).not_to include('calendar_token', 'nonce')
    expect(Agenda::Subscription.sole.account_user_id).to eq(member.id)
    post "#{path}/link", params: { account_user_id: member.id }, headers: other.user.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    put "/api/v1/accounts/#{create(:account).id}/agenda/subscription", headers: auth
    expect(response).to have_http_status(:unauthorized)
  end

  it 'keeps feed credentials out of logs and caches and rejects missing or altered secrets' do
    put path, headers: auth
    post "#{path}/link", headers: auth
    uri = URI.parse(response.parsed_body.fetch('url'))
    get uri.request_uri
    expect(response).to have_http_status(:ok)
    expect(request.filtered_path.include?('[FILTERED]')).to be(true)
    expect(response.headers['Cache-Control']).to include('no-store')
    get uri.path
    expect(response).to have_http_status(:not_found)
    get "#{uri.request_uri}x"
    expect(response).to have_http_status(:not_found)
    get uri.path, params: { calendar_token: member.id }
    expect(response).to have_http_status(:not_found)
  end

  it 'exports a complete UTC snapshot with a stable UID and no guest, service, staff or other calendar data' do
    put path, headers: auth
    booking
    calendar.events.create!(account_user: other, kind: 'appointment', title: 'Private', starts_at: 2.days.from_now, ends_at: 3.days.from_now)
    calendar.events.create!(account_user: member, kind: 'event', title: 'Personal', starts_at: 3.days.from_now, ends_at: 4.days.from_now)
    link = URI.parse(Agenda::Subscription.sole.private_url).request_uri
    get link
    expect(response.media_type).to eq('text/calendar')
    expect(response.body.scan('BEGIN:VEVENT').length).to eq(1)
    expect(response.body).to include('DTSTART:20270314T063000Z', 'DTEND:20270314T073000Z')
    expect(response.body).not_to include('Sensitive', 'Secret', 'Private', user.name, 'manage', 'Personal')
    uid = response.body[/UID:(.+)\r/, 1]
    expect(uid).to match(/\A[0-9a-f]{48}@agenda\z/)
    booking.update!(starts_at: booking.starts_at + 1.day, ends_at: booking.ends_at + 1.day)
    get link
    expect(response.body).to include(uid, 'DTSTART:20270315T063000Z')
  end

  it 'removes reassigned and cancelled appointments from the next read' do
    put path, headers: auth
    link = URI.parse(Agenda::Subscription.sole.private_url).request_uri
    booking.update!(account_user: other)
    get link
    expect(response.body).not_to include('BEGIN:VEVENT')
    booking.update!(account_user: member)
    booking.destroy!
    get link
    expect(response.body).not_to include('BEGIN:VEVENT')
  end

  it 'permanently invalidates on rotation, revocation, removal and regrant' do
    put path, headers: auth
    old = URI.parse(Agenda::Subscription.sole.private_url).request_uri
    put path, headers: auth
    get old
    expect(response).to have_http_status(:not_found)
    revoked = URI.parse(Agenda::Subscription.sole.private_url).request_uri
    delete path, headers: auth
    get revoked
    expect(response).to have_http_status(:not_found)
    put path, headers: auth
    removed = URI.parse(Agenda::Subscription.sole.private_url).request_uri
    member.update!(access_permissions: ['agenda_manage'])
    get removed
    expect(response).to have_http_status(:not_found)
    member.update!(access_permissions: ['settings_agenda_manage'])
    put path, headers: auth
    get removed
    expect(response).to have_http_status(:not_found)
  end

  context 'with a simulated Google connection' do
    let(:origin) { 'https://calendar.example.test' }
    let(:callback) { auth.merge('Origin' => origin, 'X-Requested-With' => 'XMLHttpRequest') }
    let(:google) { 'https://www.googleapis.com/calendar/v3/calendars' }
    let(:token) { 'https://oauth2.googleapis.com/token' }
    let(:json) { { 'Content-Type' => 'application/json' } }

    around do |example|
      with_modified_env AGENDA_GOOGLE_CLIENT_ID: 'test', AGENDA_GOOGLE_CLIENT_SECRET: 'dummy', FRONTEND_URL: origin do
        example.run
      end
    end

    before do
      skip 'Requires Rails encryption test keys' unless Chatwoot.encryption_configured?
      stub_request(:post, token).to_return(headers: json, body: { access_token: 'test-access', refresh_token: 'test-refresh',
                                                                  scope: Agenda::GoogleCalendar::SCOPE, expires_in: 3600 }.to_json)
      stub_request(:post, google).to_return(headers: json, body: { id: 'test-calendar' }.to_json)
    end

    it 'rejects wrong origins and rechecks the grant before exchanging a code' do
      post "#{path}/google", params: { authorization_code: 'fake' }, headers: callback.merge('Origin' => 'https://elsewhere.example.test')
      expect(response).to have_http_status(:forbidden)
      member.update!(access_permissions: ['agenda_manage'])
      post "#{path}/google", params: { authorization_code: 'fake' }, headers: callback
      expect(response).to have_http_status(:unauthorized)
      expect(WebMock).not_to have_requested(:post, token)
    end

    it 'encrypts the token and stops updates on disconnect' do
      booking
      post "#{path}/google", params: { authorization_code: 'fake' }, headers: callback
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('test-refresh', 'test-access')
      record = Agenda::Subscription.sole
      expect(record.encrypted_attribute?(:google_refresh_token)).to be(true)
      delete "#{path}/disconnect", headers: auth
      expect(record.reload.google_refresh_token).to be_nil
      Agenda::GoogleSyncJob.perform_now(record.id)
      expect(WebMock).to have_requested(:post, token).once
    end

    it 'syncs only assigned bookings once, updates and removes copies and stops jobs on revocation' do
      post "#{path}/google", params: { authorization_code: 'fake' }, headers: callback
      record = Agenda::Subscription.sole
      url = "#{google}/test-calendar/events"
      id = Agenda::PersonalCalendar.new(member).uid(booking)
      stub_request(:post, url).to_return(headers: json, body: '{}')
      stub_request(:put, "#{url}/#{id}").to_return(headers: json, body: '{}')
      stub_request(:delete, "#{url}/#{id}").to_return(status: 204)
      2.times { Agenda::GoogleSyncJob.perform_now(record.id) }
      expect(WebMock).to have_requested(:post, url).with { |r| r.body.exclude?('Secret') && r.body.exclude?('Sensitive') }.once
      booking.update!(starts_at: booking.starts_at + 1.hour, ends_at: booking.ends_at + 1.hour)
      Agenda::GoogleSyncJob.perform_now(record.id)
      expect(WebMock).to have_requested(:put, "#{url}/#{id}").once
      booking.update!(account_user: other)
      Agenda::GoogleSyncJob.perform_now(record.id)
      expect(WebMock).to have_requested(:delete, "#{url}/#{id}").once
      member.update!(access_permissions: [])
      expect(Agenda::Subscription.exists?(record.id)).to be(false)
      Agenda::GoogleSyncJob.perform_now(record.id)
      expect(WebMock).to have_requested(:post, token).times(5)
    end
  end
end
