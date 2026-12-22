require 'rails_helper'

RSpec.describe 'Agenda agent and business hours', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:user) { create(:user, account: account) }
  let(:member) { user.account_users.first }
  let!(:calendar) { Agenda::Calendar.create!(account: account, published: true, time_zone: 'America/Sao_Paulo') }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:url) { "/book/#{calendar.public_id}" }
  let(:headers) { admin.create_new_auth_token }
  let(:target) { "#{path}/agents/#{user.id}/availability" }
  let(:shifts) do
    [%w[07:00 10:30], %w[11:30 12:00], %w[14:00 20:00]].map { |a, b| { weekday: 1, opens_at: a, closes_at: b } }
  end
  let(:service) { calendar.services.create!(name: 'Intro', duration: 30, account_users: [member]) }
  let(:extra) { calendar.services.create!(name: 'Call', duration: 30, account_users: [member]) }
  let(:selection) { { service_ids: [service.id, extra.id], provider_key: 'any' } }

  around { |example| travel_to(Time.utc(2027, 1, 1)) { example.run } }

  before do
    member.update!(access_permissions: ['agenda_manage'])
    allow(Rack::Attack.cache.store).to receive(:increment).and_return(1)
  end

  it 'prefers whole hours and includes exact half-hour shift openings for a service that fits' do
    [%w[07:30 10:00], %w[14:30 16:00], %w[20:30 23:00]].each do |first, last|
      Agenda::Shift.create!(account_user: member, weekday: 1, opens_at: first, closes_at: last)
    end
    expect(monday_slots).to eq(%w[07:30 08:00 09:00 14:30 15:00 20:30 21:00 22:00])
    service.update!(duration: 120)
    expect(monday_slots).to eq(%w[07:30 20:30])
  end

  it 'offers a half hour only when the selected provider is released at that time' do
    Agenda::Shift.create!(account_user: member, weekday: 1, opens_at: '07:00', closes_at: '12:00')
    event = calendar.events.create!(account_user: member, title: 'Service', kind: 'appointment',
                                    starts_at: '2027-01-04T10:00Z', ends_at: '2027-01-04T11:30Z')
    expect(monday_slots).to eq(%w[08:30 09:00 10:00 11:00])
    event.update!(ends_at: '2027-01-04T11:15Z')
    expect(monday_slots).to eq(%w[09:00 10:00 11:00])
    get "#{url}/providers", params: selection.merge(starts_at: '2027-01-04T11:30:00Z')
    expect(response).to have_http_status(:conflict)
  end

  def monday_slots
    get "#{url}/slots", params: selection.merge(date: '2027-01-04')
    response.parsed_body.fetch('2027-01-04').map { |time| Time.rfc3339(time).in_time_zone(calendar.zone).strftime('%H:%M') }
  end

  it 'only lets Manage Agents read or change the selected membership, without access to business settings' do
    manager = create(:user, account: account)
    manager.account_users.first.update!(access_permissions: ['settings_agents_manage'])
    auth = manager.create_new_auth_token
    put target, params: { shifts: shifts }, headers: auth, as: :json
    expect(response).to have_http_status(:no_content)
    get target, headers: auth
    expect(response.parsed_body).to eq('shifts' => shifts.map(&:stringify_keys), 'time_zone' => 'America/Sao_Paulo')
    put "#{path}/business_hours", params: { shifts: [] }, headers: auth, as: :json
    expect(response).to have_http_status(:unauthorized)
    put target, params: { shifts: [], user_id: admin.id }, headers: auth, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(Agenda::Shift.where(account_user: member).count).to eq(3)
    put target, params: { shifts: [] }, headers: auth, as: :json
    expect(Agenda::Shift.where(account_user: member)).to be_empty
  end

  it 'rejects out-of-account targets for managers' do
    foreign = create(:user, account: create(:account))
    other = "#{path}/agents/#{foreign.id}/availability"
    get other, headers: headers
    expect(response).to have_http_status(:not_found)
    put other, params: { shifts: shifts }, headers: headers, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'prevents self-service and raw schedule access even with both Agenda grants' do
    Agenda::Shift.create!(shifts.first.merge(account_user: member))
    auth = user.create_new_auth_token
    [[], ['agenda_manage'], ['settings_agenda_manage'], %w[agenda_manage settings_agenda_manage]].each do |grants|
      member.update!(access_permissions: grants)
      get target, headers: auth
      expect(response).to have_http_status(:unauthorized)
      put target, params: { shifts: [] }, headers: auth, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    %w[calendar settings].each do |route|
      get "#{path}/#{route}", headers: auth
      expect(response.parsed_body.fetch('providers')).to all(satisfy { |item| !item.key?('shifts') })
    end
    expect(Agenda::Shift.where(account_user: member).count).to eq(1)
  end

  it 'removes both legacy schedule routes' do
    routes = Rails.application.routes
    [[:put, 'availability'], [:get, 'availability'], [:put, 'hours/1']].each do |method, old|
      expect { routes.recognize_path("#{path}/#{old}", method: method) }.to raise_error(ActionController::RoutingError)
    end
  end

  it 'rejects overlaps, unsorted ranges, invalid clocks and invalid weekdays before replacing saved hours' do
    put target, params: { shifts: shifts.first(2) }, headers: headers, as: :json
    [shifts.reverse, [shifts.first, shifts.first], [shifts.first.merge(opens_at: '24:00')],
     [shifts.last.merge(weekday: 7)], [shifts.first.merge(opens_at: '10:30')]].each do |rows|
      put target, params: { shifts: rows }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(Agenda::Shift.where(account_user: member).count).to eq(2)
  end

  it 'intersects both schedules in local minutes, fits exact ends and rejects gaps and conflicts on commit' do
    business = [{ weekday: 1, opens_at: '08:00', closes_at: '19:00' }]
    put "#{path}/business_hours", params: { shifts: business }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    put target, params: { shifts: shifts }, headers: headers, as: :json
    calendar.events.create!(account_user: member, title: 'Away', kind: 'event', starts_at: '2027-01-04T18:00Z', ends_at: '2027-01-04T19:00Z')
    get "#{url}/slots", params: selection.merge(date: '2027-01-04')
    times = response.parsed_body.fetch('2027-01-04').map { |time| Time.rfc3339(time).utc.strftime('%H:%M') }
    expect(times).to eq(%w[11:00 12:00 17:00 19:00 20:00 21:00])
    expect(times).not_to include('10:45', '12:30', '12:45', '14:30', '17:15', '21:15')
    expect(response.parsed_body['2027-01-05']).to be_empty
    post url, params: selection.merge(starts_at: '2027-01-04T12:45:00Z', duration: 60, subtotal_cents: 0, total_cents: 0, currency: 'BRL'), as: :json
    expect(response).to have_http_status(:conflict)
    put "#{path}/business_hours", params: { shifts: [] }, headers: admin.create_new_auth_token, as: :json
    expect do
      Agenda::Availability.new(calendar.reload, selection).provider_at(Time.utc(2027, 1, 4, 11))
    end.to raise_error(CustomExceptions::Agenda::Unavailable)
  end

  it 'previews one public identity, never holds or substitutes an alternative when the chosen member becomes busy' do
    selection
    other = admin.account_users.first
    [extra, service].each { |item| item.account_users << other }
    [member, other].each { |item| Agenda::Shift.create!(shifts.first.merge(account_user: item)) }
    attrs = selection.merge(starts_at: '2027-01-04T11:00:00Z')
    get "#{url}/providers", params: attrs
    match = response.parsed_body
    expect(match).to match('name' => user.available_name, 'key' => a_string_matching(/\A[a-f0-9]{64}\z/))
    expect(calendar.events).to be_empty
    expect(account.contacts).to be_empty
    calendar.events.create!(account_user: member, title: 'Away', kind: 'event', starts_at: attrs[:starts_at], ends_at: '2027-01-04T12:00Z')
    fields = attrs.merge(duration: 60, subtotal_cents: 0, total_cents: 0, currency: 'BRL', guest_name: 'Demo',
                         guest_email: 'guest@example.test', request_id: SecureRandom.uuid)
    post url, params: fields.merge(provider_key: match['key']), as: :json
    expect(response).to have_http_status(:conflict)
    get "#{url}/providers", params: attrs
    expect(response.parsed_body['name']).to eq(admin.available_name)
    post url, params: fields.merge(provider_key: response.parsed_body['key']), as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.last.account_user).to eq(other)
  end
end
