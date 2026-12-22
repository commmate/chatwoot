require 'rails_helper'

RSpec.describe 'Property availability imports', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:calendar) { Agenda::Calendar.create!(account: account, published: true, time_zone: 'America/New_York') }
  let(:user) { create(:user, account: account) }
  let(:auth) { user.create_new_auth_token }
  let(:unit) { calendar.services.create!(name: 'Cove', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00', price_cents: 2200) }
  let(:base) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:path) { "#{base}/properties/#{unit.id}" }
  let(:guest) { "/book/#{calendar.public_id}" }
  let(:url) { 'https://www.airbnb.com/calendar/ical/123.ics?s=sample-private' }
  let(:file) { Rails.root.join('spec/fixtures/agenda/airbnb.ics').read }
  let(:feed) { Agenda::PropertyCalendar.create!(service: unit, provider: 'airbnb', source_url: url) }
  let(:params) do
    { service_ids: [unit.id], rate_version: unit.rate_version, guest_count: 2, arrival: '2027-02-02', departure: '2027-02-04',
      check_in: '15:00', check_out: '11:00', nights: 2, currency: 'BRL', subtotal_cents: 4400, total_cents: 4400,
      guest_name: 'Guest Sample', guest_email: 'sample@example.test', request_id: SecureRandom.uuid }
  end

  around { |example| travel_to(Time.utc(2027, 1, 2)) { example.run } }

  before do
    user.account_users.first.update!(access_permissions: ['settings_agenda_manage'])
    store = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| store.increment(*args, **options) }
    allow(Agenda::PropertySource).to receive(:fetch).and_return(file)
  end

  def refresh
    post "#{path}/airbnb/refresh", headers: auth
    expect(response).to have_http_status(:no_content)
    Agenda::PropertyImportJob.perform_now(feed.id, feed.reload.refresh_id)
  end

  it 'requires Manage Agenda and authenticated membership for reads and writes' do
    get path
    expect(response).to have_http_status(:unauthorized)
    [[], ['agenda_manage'], ['settings_agents_manage']].each do |grants|
      user.account_users.first.update!(access_permissions: grants)
      get path, headers: auth
      expect(response).to have_http_status(:unauthorized)
      delete "#{path}/airbnb/import", headers: auth
      expect(response).to have_http_status(:unauthorized)
      put "#{path}/booking/import", headers: auth, params: { source_url: url }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    expect(Agenda::PropertyCalendar.count).to eq(0)
  end

  it 'rejects foreign properties, providers, ordinary services and another account path' do
    other = Agenda::Calendar.create!(account: create(:account))
    foreign = other.services.create!(name: 'Foreign', stay: true, max_guests: 1, check_in: '12:00', check_out: '10:00')
    normal = calendar.services.create!(name: 'Consultation', duration: 20)
    [foreign, normal].each do |service|
      put "#{base}/properties/#{service.id}/airbnb/import", params: { source_url: url }, headers: auth, as: :json
      expect(response).to have_http_status(:not_found)
    end
    post "#{path}/other/refresh", headers: auth
    expect(response).to have_http_status(:not_found)
    get "/api/v1/accounts/#{other.account_id}/agenda/properties/#{foreign.id}", headers: auth
    expect(response).to have_http_status(:unauthorized)
    expect(Agenda::PropertyCalendar.count).to eq(0)
  end

  it 'encrypts input, filters parameters and only queues IDs, even for a manager without scheduling rights' do
    put "#{path}/airbnb/import", params: { source_url: url }, headers: auth, as: :json
    expect(response).to have_http_status(:no_content)
    expect(request.filtered_parameters['source_url']).to eq('[FILTERED]')
    record = Agenda::PropertyCalendar.sole
    expect(record.source_url_before_type_cast).not_to include('sample-private')
    expect(record.reload.source_url).to eq(url)
    expect(record.refresh_id).to be_present
    get path, headers: auth
    expect(response.body).not_to include('sample-private', 'source_url', 'feed_nonce', 'refresh_id')
    expect(response.parsed_body.fetch('sources').first).to include('syncing' => true)
  end

  it 'validates settings and refuses to fetch when encryption is unavailable' do
    put "#{path}/airbnb/import", params: { source_url: 'http://127.0.0.1/x' }, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    put "#{path}/airbnb/import", params: { source_url: url }, headers: auth, as: :json
    expect(response).to have_http_status(:service_unavailable)
    expect(Agenda::PropertyCalendar.count).to eq(0)
  end

  it 'prevents a booking from using a second unit’s imports and keeps all source data private' do
    other = calendar.services.create!(name: 'Studio', stay: true, max_guests: 2, check_in: '15:00', check_out: '11:00')
    feed
    refresh
    get "#{guest}/nights", params: { service_id: other.id, date: '2027-02-01' }
    expect(response.parsed_body).to include('2027-02-03')
    get "#{base}/properties/#{other.id}", headers: auth
    expect(response.parsed_body['sources']).to all(include('configured' => false, 'ranges' => []))
    post "#{guest}/quote", params: params, as: :json
    expect(response).to have_http_status(:conflict)
    get guest
    expect(response.body).not_to include('sample-private', 'source_url', 'sample-a', '2027-02-03')
  end

  it 'blocks a night for both staff and guests and refuses a stale quote before creating any contact' do
    post "#{guest}/quote", params: params, as: :json
    expect(response).to have_http_status(:ok)
    feed
    refresh
    post guest, params: params, as: :json
    expect(response).to have_http_status(:conflict)
    user.account_users.first.update!(access_permissions: %w[settings_agenda_manage agenda_manage])
    post "#{base}/events", params: params.merge(kind: 'appointment'), headers: auth, as: :json
    expect(response).to have_http_status(:conflict)
    expect(calendar.events).to be_empty
    expect(account.contacts).to be_empty
    get "#{guest}/nights", params: { service_id: unit.id, date: '2027-02-01', arrival: '2027-02-01' }
    expect(response.parsed_body.last).to eq('2027-02-03')
  end

  it 'retains independent overlapping holds, respects turnover, and removes only the requested source' do
    feed
    refresh
    booking = Agenda::PropertyCalendar.create!(service: unit, provider: 'booking', source_url: 'https://ical.booking.com/v1/export?t=test',
                                               refresh_id: SecureRandom.uuid, requested_at: Time.current)
    allow(Agenda::PropertySource).to receive(:fetch).and_return(Rails.root.join('spec/fixtures/agenda/booking.ics').read)
    Agenda::PropertyImportJob.perform_now(booking.id, booking.refresh_id)
    get "#{guest}/nights", params: { service_id: unit.id, date: '2027-02-01' }
    expect(response.parsed_body).to include('2027-02-02', '2027-02-08')
    expect(response.parsed_body).not_to include('2027-02-03', '2027-02-05', '2027-02-07')
    delete "#{path}/airbnb/import", headers: auth
    get "#{guest}/nights", params: { service_id: unit.id, date: '2027-02-01' }
    expect(response.parsed_body).to include('2027-02-03', '2027-02-04')
    expect(response.parsed_body).not_to include('2027-02-05')
    unit.update!(check_out: '16:00')
    get "#{guest}/nights", params: { service_id: unit.id, date: '2027-02-01' }
    expect(response.parsed_body).not_to include('2027-02-04', '2027-02-08')
  end

  it 'replaces snapshots idempotently and never deletes an overlapping pending reservation' do
    post guest, params: params, as: :json
    original = calendar.events.sole
    feed
    2.times { refresh }
    expect(feed.reload.nights).to eq([%w[2027-02-03 2027-02-06]])
    get path, headers: auth
    expect(response.parsed_body.fetch('sources').first['conflicts']).to eq([%w[2027-02-02 2027-02-04]])
    allow(Agenda::PropertySource).to receive(:fetch).and_return(file.sub('20270203', '20270204'))
    refresh
    expect(feed.reload.nights).to eq([%w[2027-02-04 2027-02-06]])
    allow(Agenda::PropertySource).to receive(:fetch).and_return(file.sub('SUMMARY:', "STATUS:CANCELLED\nSUMMARY:"))
    refresh
    expect(feed.reload.nights).to be_empty
    expect(calendar.events.sole.attributes).to eq(original.attributes)
  end

  it 'keeps dates on errors, suppresses sensitive diagnostics and ignores stale jobs' do
    feed
    refresh
    prior = feed.reload.last_success_at
    travel 2.hours
    allow(Agenda::PropertySource).to receive(:fetch).and_raise(SocketError, url)
    refresh
    expect(feed.reload).to have_attributes(failure: 'fetch', last_success_at: prior)
    allow(Agenda::PropertySource).to receive(:fetch).and_return(file.delete_suffix("END:VCALENDAR\n"))
    refresh
    expect(feed.reload).to have_attributes(failure: 'invalid', last_success_at: prior)
    post "#{path}/airbnb/refresh", headers: auth
    old = feed.reload.refresh_id
    delete "#{path}/airbnb/import", headers: auth
    expect(Agenda::PropertySource).not_to receive(:fetch)
    Agenda::PropertyImportJob.perform_now(feed.id, old)
    expect(Agenda::PropertyCalendar.count).to eq(0)
  end

  it 'protects the original request when imported nights change between review and confirmation' do
    user.account_users.first.update!(access_permissions: %w[settings_agenda_manage agenda_manage])
    post guest, params: params, as: :json
    original = calendar.events.sole
    feed
    refresh
    get "#{base}/events", params: { pending: true }, headers: auth
    expect(response.parsed_body.sole['import_conflict']).to be(true)
    decision = { decision: 'confirm', channels_checked: true }
    post "#{base}/events/#{original.id}/review", params: decision, headers: auth, as: :json
    expect(response).to have_http_status(:conflict)
    expect(original.reload).to be_stay_request
    delete "#{path}/airbnb/import", headers: auth
    post "#{base}/events/#{original.id}/review", params: decision, headers: auth, as: :json
    expect(response).to have_http_status(:no_content)
    expect(original.reload.kind).to eq('appointment')
  end

  it 'discards a result when the source is replaced during a fetch' do
    feed
    refresh
    allow(Agenda::PropertySource).to receive(:read) do
      put "#{path}/airbnb/import", params: { source_url: "#{url}-changed" }, headers: auth, as: :json
      file.sub('20270203', '20270204')
    end
    refresh
    expect(feed.reload).to be_refreshing
    expect(feed.nights).to eq([%w[2027-02-03 2027-02-06]])
  end

  it 'keeps confirmed reservations and maintenance after removing overlapping imports' do
    user.account_users.first.update!(access_permissions: %w[settings_agenda_manage agenda_manage])
    post "#{base}/events", params: params.merge(kind: 'appointment'), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    post "#{base}/events", params: params.merge(kind: 'block', arrival: '2027-02-04', departure: '2027-02-06'), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    feed
    refresh
    get path, headers: auth
    expect(response.parsed_body.fetch('sources').first['conflicts'].size).to eq(2)
    delete "#{path}/airbnb/import", headers: auth
    expect(calendar.events.pluck(:kind)).to contain_exactly('appointment', 'block')
    get "#{guest}/nights", params: { service_id: unit.id, date: '2027-02-01' }
    expect(response.parsed_body).not_to include('2027-02-02', '2027-02-03', '2027-02-04', '2027-02-05')
    expect(response.parsed_body).to include('2027-02-06')
  end

  it 'runs an initial pull, deduplicates hourly jobs, and ignores in-flight responses after replacement' do
    put "#{path}/airbnb/import", params: { source_url: url }, headers: auth, as: :json
    source = Agenda::PropertyCalendar.sole
    expect(Agenda::PropertySource).to receive(:fetch).once.and_return(file)
    2.times { Agenda::PropertyImportJob.perform_now(source.id, source.refresh_id) }
    expect(source.reload.nights).to eq([%w[2027-02-03 2027-02-06]])
    travel 1.hour
    expect { 2.times { Agenda::PropertyImportJob.perform_now } }.to have_enqueued_job(Agenda::PropertyImportJob).once
    old = source.reload.refresh_id
    put "#{path}/airbnb/import", params: { source_url: "#{url}-changed" }, headers: auth, as: :json
    Agenda::PropertyImportJob.perform_now(source.id, old)
    expect(source.reload.refresh_id).not_to eq(old)
    expect(source.nights).to eq([%w[2027-02-03 2027-02-06]])
  end
end
