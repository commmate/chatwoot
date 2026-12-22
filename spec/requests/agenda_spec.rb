require 'rails_helper'

RSpec.describe 'Agenda', type: :request do
  let(:account) do
    create(:account, reporting_timezone: 'America/Sao_Paulo').tap do |record|
      record.enable_features!('commmate_agenda', 'commmate_booking_messages')
    end
  end
  let(:agent) { create(:user, account: account) }
  let(:provider) { agent.account_users.first }
  let(:other) { create(:user, account: account).account_users.first }
  let!(:calendar) { Agenda::Calendar.create!(account: account, published: true) }
  let(:manicure) { calendar.services.create!(name: 'Manicure', duration: 30, price_cents: 3550, account_users: [provider, other]) }
  let(:pedicure) { calendar.services.create!(name: 'Pedicure', duration: 45, price_cents: 4500, account_users: [provider]) }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:public_path) { "/book/#{calendar.public_id}" }
  let(:selection) { { service_ids: [manicure.id, pedicure.id], date: '2027-01-04' } }
  let(:booking) do
    selection.merge(request_id: SecureRandom.uuid, duration: 75, subtotal_cents: 8050, total_cents: 8050, currency: 'BRL',
                    starts_at: '2027-01-04T12:00:00Z', guest_name: 'Mari', guest_phone: '+55 (11) 98888-7777')
  end
  let(:event) { { provider_id: provider.id, kind: 'event', title: 'Lunch', starts_at: '2027-01-04T10:15', duration: 30 } }

  before do
    # MockRedis does not implement the pipelined commands used by Rails 8 counters.
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
    travel_to Time.utc(2027, 1, 2, 12)
    [provider, other].each do |member|
      member.update!(access_permissions: ['agenda_manage'])
      Agenda::Shift.create!(account_user: member, weekday: 1, opens_at: '09:00', closes_at: '11:00')
    end
  end

  it 'defaults the public booking and management pages to Brazilian Portuguese with an explicit English option' do
    [public_path, "#{public_path}/manage"].each do |url|
      get url, headers: { 'Accept-Language' => 'en-US,en;q=0.9' }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('<html lang="pt-BR">')
      get url, params: { locale: 'en' }
      expect(response.body).to include('<html lang="en">')
    end
  end

  describe 'public service catalog' do
    let(:rental) { calendar.services.create!(name: 'Cabin', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00', price_cents: nil) }

    it 'uses eligible public services independent of available dates and keeps hidden services in staff settings' do
      admin = create(:user, :administrator, account: account)
      auth = admin.create_new_auth_token
      Agenda::Shift.where(account_user: [provider, other]).delete_all
      ids = [manicure.id, rental.id]
      expect(calendar.public_services.ids).to match_array(ids)
      patch "#{path}/services/#{rental.id}", params: { active: false }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      patch "#{path}/services/#{rental.id}", params: { active: false }, headers: auth, as: :json
      expect(calendar.public_services.ids).to eq([manicure.id])
      get "#{path}/settings", headers: auth
      expect(response.parsed_body['services'].find { |item| item['id'] == rental.id }).to include('active' => false)
      manicure.update!(active: false)
      patch "#{path}/services/#{rental.id}", params: { active: true }, headers: auth, as: :json
      expect(calendar.public_services.ids).to eq([rental.id])
      rental.update!(active: false)
      expect(calendar.public_services).to be_empty
    end

    it 'rejects stale selections across public availability, pricing and submission even with an active service' do
      pedicure.update!(active: false)
      %w[providers slots].each do |endpoint|
        get "#{public_path}/#{endpoint}", params: selection
        expect(response).to have_http_status(:not_found)
      end
      post "#{public_path}/quote", params: selection, as: :json
      expect(response).to have_http_status(:not_found)
      post public_path, params: booking.merge(active: true, staff: true), as: :json
      expect(response).to have_http_status(:not_found)
      expect(account.contacts).to be_empty
      post "#{path}/events", params: booking.merge(kind: 'appointment', provider_id: provider.id), headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
    end

    it 'excludes an inactive stay from the public page and prevents direct nights or reservation requests' do
      rental.update!(active: false)
      get public_path, params: { stay: rental.id }
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(rental.name)
      get "#{public_path}/nights", params: { service_id: rental.id, date: '2027-01-04' }
      expect(response).to have_http_status(:not_found)
      post public_path, params: booking.merge(service_ids: [rental.id], arrival: '2027-01-04', departure: '2027-01-05'), as: :json
      expect(response).to have_http_status(:not_found)
      expect(calendar.events).to be_empty
    end
  end

  describe 'public booking' do
    it 'offers only continuous slots, excludes busy time and shows the booking on the provider agenda' do
      post "#{path}/events", params: event, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      get "#{public_path}/slots", params: selection
      expect(response.parsed_body['2027-01-04']).to eq([booking[:starts_at]])
      post public_path, params: booking.merge(provider_id: other.id, contact_id: 111), as: :json
      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('duration' => 75, 'subtotal_cents' => 8050, 'total_cents' => 8050)
      expect(response.body).not_to include('guest_', 'account_user_id')
      get "#{public_path}/slots", params: selection
      expect(response.parsed_body.values.flatten).to be_empty
    end

    it 'restricts guest data to the assigned provider' do
      post public_path, params: booking, as: :json
      get "#{path}/events", params: { date: '2027-01-04' }, headers: agent.create_new_auth_token
      expect(response.parsed_body.pluck('title')).to eq(['Manicure + Pedicure'])
      expect(response.parsed_body.first).to include('guest_name' => 'Mari', 'guest_phone' => '+5511988887777', 'account_user_id' => provider.id)
      get "#{path}/events", params: { date: '2027-01-04' }, headers: other.user.create_new_auth_token
      expect(response.parsed_body).to be_empty
    end

    it 'rejects stale, off-hours, overlapping and shortened bookings' do
      post public_path, params: booking.merge(duration: 30), as: :json
      expect(response).to have_http_status(:conflict)
      post public_path, params: booking.merge(starts_at: '2027-01-04T13:00:00Z'), as: :json
      expect(response).to have_http_status(:conflict)
      post public_path, params: booking.merge(guest_phone: '', guest_email: 'mari@example.org'), as: :json
      expect(response).to have_http_status(:created)
      post public_path, params: booking.merge(starts_at: '2027-01-04T12:15:00Z'), as: :json
      expect(response).to have_http_status(:conflict)
      expect(calendar.events.count).to eq(1)
    end

    it 'requires valid contact details, a name and a unique non-empty service selection' do
      [{ guest_name: ' ' }, { guest_phone: '' }, { guest_phone: 'abc' }, { guest_email: 'x' }, { service_ids: [] },
       { service_ids: [manicure.id, manicure.id] }].each do |invalid|
        post public_path, params: booking.merge(invalid), as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(calendar.events).to be_empty
    end

    it 'does not combine two providers, accept foreign services or book a suspended account' do
      pedicure.account_users = [other]
      manicure.account_users = [provider]
      get "#{public_path}/slots", params: selection
      expect(response.parsed_body.values.flatten).to be_empty
      foreign = Agenda::Calendar.create!(account: create(:account)).services.create!(name: 'Foreign', duration: 45, price_cents: 0)
      post public_path, params: booking.merge(service_ids: [manicure.id, foreign.id]), as: :json
      expect(response).to have_http_status(:not_found)
      account.suspended!
      get "#{public_path}/slots", params: selection
      expect(response).to have_http_status(:not_found)
    end

    it 'links only the exact matching phone in this account without disclosing or changing the existing contact' do
      client = create(:contact, account: account, name: 'Original', phone_number: '+5511988887777', email: 'private@example.test', blocked: true)
      client.add_labels(['private'])
      create(:contact, phone_number: client.phone_number)
      post public_path, params: booking, as: :json
      expect(response).to have_http_status(:created)
      expect(response.parsed_body.keys).to match_array(%w[items currency duration coupon percentage subtotal_cents discount_cents total_cents])
      expect(response.body).not_to include('Original', 'private', 'Mari', client.phone_number)
      expect(calendar.events.sole).to have_attributes(contact: client, guest_name: 'Mari', conversation: nil, booking_origin: 'public')
      expect(client.reload).to have_attributes(name: 'Original', email: 'private@example.test', blocked: true)
      expect(client.label_list).to include('private')
    end

    it 'normalizes email and fills a blank name without changing an existing phone' do
      client = create(:contact, account: account, name: nil, phone_number: '+12025550102', email: 'demo@example.test')
      post public_path, params: booking.except(:guest_phone).merge(guest_email: ' Demo@Example.Test '), as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.sole).to have_attributes(contact: client, guest_email: 'demo@example.test', guest_phone: nil)
      expect(client.reload).to have_attributes(name: 'Mari', phone_number: '+12025550102')
    end

    it 'creates a separate contact for a different country code and never matches by name' do
      create(:contact, name: 'Mari', account: account, phone_number: '+5511988887777')
      create(:contact, phone_number: '+12025550101')
      post public_path, params: booking.merge(guest_phone: '+1 (202) 555-0101'), as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.sole.contact).to have_attributes(account: account, name: 'Mari', phone_number: '+12025550101')
      expect(account.contacts.count).to eq(2)
    end

    it 'keeps an ambiguous legacy phone unlinked without revealing the duplicates' do
      create(:contact, account: account, phone_number: '+5511988887777')
      duplicate = create(:contact, account: account)
      duplicate.phone_number = '+5511988887777'
      duplicate.save!(validate: false)
      post public_path, params: booking, as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.sole.contact).to be_nil
      expect(account.contacts.count).to eq(2)
      expect(response.body).not_to include('contact', 'duplicate', 'ambiguous')
    end

    it 'rejects two contact methods or invalid numbers and rolls back contact changes on a failed event' do
      [booking.merge(guest_email: 'also@example.test'), booking.merge(guest_phone: '+000000000'), booking.merge(guest_phone: '12345678'),
       booking.merge(guest_phone: nil, guest_email: "#{('x' * 245)}@example.test")].each do |data|
        post public_path, params: data, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(account.contacts).to be_empty
      expect(calendar.events).to be_empty
    end

    it 'returns only public catalog fields and blocks every booking endpoint after unpublishing' do
      manicure
      create(:contact, account: account, name: 'Hidden client')
      calendar.services.create!(name: 'Unassigned service', duration: 20)
      get public_path
      payload = JSON.parse(Nokogiri::HTML(response.body).at_css('#app')['data-calendar'])
      expect(payload.keys).to match_array(%w[name services currency time_zone today site_key messaging])
      expect(payload['services'].sole.keys).to match_array(%w[id name price_cents duration])
      expect(response.body).not_to include('Hidden client', 'Unassigned service', agent.email)
      expect(response.headers['Cache-Control']).to include('no-store')
      calendar.update!(published: false)
      [public_path, "#{public_path}/slots"].each do |url|
        get url, params: selection
        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(manicure.name, account.name)
      end
      [public_path, "#{public_path}/quote"].each do |url|
        post url, params: booking, as: :json
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'when production verification is required' do
      before do
        allow(Rails.env).to receive(:production?).and_return(true)
        allow(GlobalConfigService).to receive(:load).and_call_original
        allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SERVER_KEY', '').and_return('server-secret')
        allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SITE_KEY', '').and_return('test-site')
      end

      it 'fails closed with missing or partial keys' do
        expect(HTTParty).not_to receive(:post)
        [['', ''], ['site', ''], ['', 'secret']].each do |site, secret|
          allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SITE_KEY', '').and_return(site)
          allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SERVER_KEY', '').and_return(secret)
          post public_path, params: booking, as: :json
          expect(response).to have_http_status(:service_unavailable)
          expect(response.parsed_body).to eq('error' => 'captcha_unavailable')
        end
        expect(account.contacts).to be_empty
      end

      it 'blocks verification outages and rejected submissions while allowing a successful check' do
        data = booking.merge(h_captcha_client_response: 'test-response')
        allow(HTTParty).to receive(:post).and_raise(Net::ReadTimeout)
        post public_path, params: data, as: :json
        expect(response).to have_http_status(:service_unavailable)
        allow(HTTParty).to receive(:post).and_return(instance_double(HTTParty::Response, success?: true, parsed_response: { 'success' => false }))
        post public_path, params: data, as: :json
        expect(response).to have_http_status(:forbidden)
        expect(account.contacts).to be_empty
        allow(HTTParty).to receive(:post).and_return(instance_double(HTTParty::Response, success?: true, parsed_response: { 'success' => true }))
        post public_path, params: data, as: :json
        expect(response).to have_http_status(:created)
        expect(response.body).not_to include('server-secret', 'test-response')
      end
    end

    it 'uses server-side captcha validation' do
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SITE_KEY', '').and_return('site')
      allow(GlobalConfigService).to receive(:load).with('HCAPTCHA_SERVER_KEY', '').and_return('configured')
      post public_path, params: booking, as: :json
      expect(response).to have_http_status(:forbidden)
      expect(calendar.events).to be_empty
    end

    it 'throttles unauthenticated attempts even without captcha' do
      9.times { post public_path, params: {}, headers: { 'REMOTE_ADDR' => '192.0.2.33' }, as: :json }
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe 'prices and coupons' do
    let!(:coupon) { calendar.coupons.create!(code: 'SAVE', percentage: 15, usage_limit: 1) }
    let(:discounted) { booking.merge(coupon: 'save', total_cents: 6842) }

    it 'retains unpriced and free items separately and never redeems a coupon against a free booking' do
      manicure.update!(price_cents: nil)
      pedicure.update!(price_cents: 0)
      free = booking.merge(total_cents: 0, subtotal_cents: 0)
      post public_path, params: free.merge(coupon: 'SAVE'), as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      post public_path, params: free, as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.first.quote['items'].pluck('price_cents')).to eq([nil, 0])
      expect(coupon.reload.uses).to eq(0)
    end

    it 'discounts only priced items while including the whole duration' do
      manicure.update!(price_cents: nil)
      post public_path, params: discounted.merge(subtotal_cents: 4500, total_cents: 3825), as: :json
      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include('discount_cents' => 675, 'duration' => 75)
    end

    it 'rounds once, previews without redemption, and stores the agreed item prices and total' do
      post "#{public_path}/quote", params: selection.merge(coupon: ' save '), as: :json
      expect(response.parsed_body).to include('subtotal_cents' => 8050, 'discount_cents' => 1208, 'total_cents' => 6842)
      expect(coupon.reload.uses).to eq(0)
      post public_path, params: discounted, as: :json
      expect(response).to have_http_status(:created)
      expect(coupon.reload.uses).to eq(1)
      manicure.update!(price_cents: 0)
      expect(calendar.events.first.quote['items'].pluck('price_cents')).to eq([3550, 4500])
      expect(calendar.events.first.quote['total_cents']).to eq(6842)
      post "#{public_path}/quote", params: selection.merge(coupon: 'SAVE'), as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects foreign, disabled and invalid codes and does not consume failed requests' do
      Agenda::Calendar.create!(account: create(:account)).coupons.create!(code: 'ELSEWHERE', percentage: 20, usage_limit: 1)
      coupon.update!(active: false)
      %w[SAVE ELSEWHERE UNKNOWN].each do |code|
        post public_path, params: discounted.merge(coupon: code), as: :json
        expect(response.parsed_body).to eq('error' => 'invalid_coupon')
      end
      coupon.update!(active: true)
      post public_path, params: discounted.merge(total_cents: 1), as: :json
      expect(response).to have_http_status(:conflict)
      post public_path, params: discounted.merge(guest_phone: 'invalid'), as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(coupon.reload.uses).to eq(0)
    end

    it 'prevents duplicate submissions even if another provider is free' do
      coupon.update!(usage_limit: 2)
      pedicure.account_users = [provider, other]
      2.times { post public_path, params: discounted, as: :json }
      expect(response).to have_http_status(:conflict)
      expect(coupon.reload.uses).to eq(1)
      expect(calendar.events.count).to eq(1)
    end
  end

  describe 'account access' do
    let(:foreign_member) { create(:user, account: create(:account)).account_users.first }

    it 'limits configuration and other calendars to administrators' do
      get "#{path}/calendar", headers: agent.create_new_auth_token
      expect(response.parsed_body['providers'].pluck('id')).to eq([provider.id])
      put "#{path}/calendar", params: { published: false }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/services", params: { name: 'New', duration: 20, provider_ids: [provider.id] }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/events", params: event.merge(provider_id: other.id), headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      get "#{path}/calendar", headers: foreign_member.user.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end

    it 'accepts unpriced and free services and rejects invalid prices' do
      auth = create(:user, :administrator, account: account).create_new_auth_token
      attributes = { name: 'Filing', duration: 10 }
      [-1, 1.5].each do |invalid|
        post "#{path}/services", params: attributes.merge(price_cents: invalid), headers: auth, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      post "#{path}/services", params: attributes.merge(name: 'Consultation', price_cents: nil), headers: auth, as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.services.find_by!(name: 'Consultation').price_cents).to be_nil
      post "#{path}/services", params: attributes.merge(price_cents: 0), headers: auth, as: :json
      expect(response).to have_http_status(:created)
    end

    it 'keeps coupon administration and use counts under server control' do
      code = { code: 'TEST', percentage: 25, usage_limit: 3, uses: 1 }
      post "#{path}/coupons", params: code, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      auth = create(:user, :administrator, account: account).create_new_auth_token
      post "#{path}/coupons", params: code, headers: auth, as: :json
      expect(response).to have_http_status(:created)
      sale = calendar.coupons.first
      expect(sale.uses).to eq(0)
      patch "#{path}/coupons/#{sale.id}", params: { percentage: 101 }, headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      patch "#{path}/coupons/#{sale.id}", params: { usage_limit: 0 }, headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'supports account-scoped services and atomically replaces working hours' do
      auth = create(:user, :administrator, account: account).create_new_auth_token
      post "#{path}/services", params: { name: 'Cut', duration: 30, price_cents: 2999 }, headers: auth, as: :json
      expect(response).to have_http_status(:created)
      service = Agenda::Service.find_by!(name: 'Cut')
      patch "#{path}/services/#{service.id}", params: { provider_ids: [foreign_member.id] }, headers: auth, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(service.price_cents).to eq(2999)
      expect(service.account_users).to be_empty
      shifts = [{ weekday: 3, opens_at: '08:00', closes_at: '12:00' }, { weekday: 3, opens_at: '11:00', closes_at: '13:00' }]
      put "#{path}/agents/#{provider.user_id}/availability", params: { shifts: shifts }, headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(Agenda::Shift.where(account_user: provider).pluck(:weekday)).to eq([1])
    end

    it 'checks contact visibility, meeting location, and collisions with staff appointments' do
      contact = create(:contact, account: account)
      meeting = event.merge(kind: 'meeting', contact_id: contact.id, location: 'WhatsApp')
      post "#{path}/events", params: meeting, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      provider.update!(access_permissions: %w[agenda_manage contact_manage])
      post "#{path}/events", params: meeting.merge(location: ''), headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      post "#{path}/events", params: meeting, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      post "#{path}/events", params: booking.merge(kind: 'appointment', provider_id: provider.id), headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      post "#{path}/events", params: event, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
    end
  end

  describe 'provider preference' do
    it 'lists only qualified public display names and opaque choices for all selected services' do
      get "#{public_path}/providers", params: selection
      expect(response.parsed_body.sole.keys).to contain_exactly('key', 'name')
      expect(response.parsed_body.sole['name']).to eq(agent.available_name)
      key = response.parsed_body.sole['key']
      expect(key).not_to eq(provider.id.to_s)
      get "#{public_path}/slots", params: selection.merge(provider_key: key)
      expect(response.parsed_body['2027-01-04']).to eq([booking[:starts_at]])
      provider.update!(access_permissions: [])
      get "#{public_path}/providers", params: selection
      expect(response).to have_http_status(:not_found)
    end

    it 'deduplicates shared times and reassigns only automatic bookings when a provider gets busy' do
      pedicure.account_users << other
      get "#{public_path}/providers", params: selection
      key = response.parsed_body.first['key']
      get "#{public_path}/slots", params: selection.merge(provider_key: 'any')
      expect(response.parsed_body['2027-01-04']).to eq([booking[:starts_at]])
      post "#{path}/events", params: event.merge(starts_at: '2027-01-04T09:00'), headers: agent.create_new_auth_token, as: :json
      post public_path, params: booking.merge(provider_key: key), as: :json
      expect(response).to have_http_status(:conflict)
      expect(account.contacts).to be_empty
      post public_path, params: booking.merge(provider_key: 'any'), as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.find_by!(kind: 'appointment').account_user_id).to eq(other.id)
      post public_path, params: booking.merge(provider_key: 'any', request_id: SecureRandom.uuid), as: :json
      expect(response).to have_http_status(:conflict)
    end

    it 'unions disjoint shifts but cannot combine two providers for a long appointment' do
      pedicure.account_users << other
      Agenda::Shift.find_by!(account_user: other).update!(opens_at: '11:00', closes_at: '13:00')
      get "#{public_path}/slots", params: selection.merge(provider_key: 'any')
      expect(response.parsed_body['2027-01-04']).to eq(%w[2027-01-04T12:00:00Z 2027-01-04T14:00:00Z])
      manicure.update!(duration: 90)
      get "#{public_path}/slots", params: selection
      expect(response.parsed_body.values.flatten).to be_empty
    end

    it 'allows staff automatic scheduling without a guest identity and restricts ordinary agents to their own calendar' do
      admin = create(:user, :administrator, account: account)
      post "#{path}/events", params: booking.merge(kind: 'appointment', provider_id: 'any'), headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      expect(calendar.events.sole.account_user_id).to eq(provider.id)
      expect(calendar.events.sole.booking_origin).to eq('staff')
      expect(account.contacts).to be_empty
      pedicure.account_users << other
      get "#{path}/events/slots", params: selection.merge(provider_id: 'any'), headers: agent.create_new_auth_token
      expect(response.parsed_body.values.flatten).to be_empty
    end
  end
end
