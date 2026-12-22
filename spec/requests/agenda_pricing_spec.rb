require 'rails_helper'

RSpec.describe 'Agenda guest pricing', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let!(:calendar) { Agenda::Calendar.create!(account: account, time_zone: 'America/Sao_Paulo', published: true) }
  let(:auth) { create(:user, :administrator, account: account).create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:url) { "/book/#{calendar.public_id}" }
  let(:fields) { { name: 'Garden', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00' } }
  let(:rates) { { pricing_mode: 'extra', price_cents: 38_050, included_guests: 2, extra_guest_cents: 6500 } }
  let(:unit) { calendar.services.create!(fields.merge(rates)) }
  let(:params) do
    { service_ids: [unit.id], rate_version: unit.rate_version, guest_count: 4, arrival: '2027-04-23', departure: '2027-04-26',
      check_in: '15:00', check_out: '11:00', nights: 3, currency: 'BRL', subtotal_cents: 153_150, total_cents: 153_150,
      guest_name: 'Guest', guest_email: 'example@example.test', request_id: SecureRandom.uuid }
  end

  around { |example| travel_to(Time.utc(2027, 1, 1)) { example.run } }

  before do
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
  end

  it 'rejects a missing capacity, invalid included guests, negative or fractional cents and incomplete tiers' do
    [{ max_guests: nil }, { included_guests: 5 }, { included_guests: 1.5 }, { price_cents: nil }, { extra_guest_cents: nil },
     { extra_guest_cents: -1 }, { extra_guest_cents: 1.4 }, { pricing_mode: 'other' }].each do |invalid|
      post "#{path}/services", params: fields.merge(rates, invalid), headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    [[], [20], [0, nil, 2, 3], [1.2, 3, 4, 5], [0, -1, 2, 3], [1, 2, 3, 4, 5], [1, '2', 3, 4], {}].each do |invalid|
      post "#{path}/services", params: fields.merge(pricing_mode: 'tiered', guest_rates: invalid), headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(calendar.services).to be_empty
  end

  it 'defaults only the included allowance on entering extra pricing and preserves later edits' do
    post "#{path}/services", params: fields.merge(rates.except(:included_guests)), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    service = calendar.services.sole
    expect(service.included_guests).to eq(1)
    service.update!(included_guests: 3)
    patch "#{path}/services/#{service.id}", params: rates.except(:included_guests), headers: auth, as: :json
    expect(service.reload.included_guests).to eq(3)
  end

  it 'requires an exact integer within capacity for quotes and new public and staff bookings' do
    [nil, 0, -1, 5, '1.5', 1.9, false, [2]].each do |invalid|
      payload = params.merge(guest_count: invalid)
      post "#{url}/quote", params: payload, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      post url, params: payload, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      post "#{path}/events", params: payload.merge(kind: 'appointment'), headers: auth, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(calendar.events).to be_empty
    expect(account.contacts).to be_empty
  end

  it 'prices the entire party for each night and applies the coupon once to the subtotal' do
    coupon = calendar.coupons.create!(code: 'BRISA10', percentage: 10, usage_limit: 1)
    [38_050, 38_050, 44_550, 51_050].each_with_index do |nightly, i|
      post "#{url}/quote", params: params.merge(guest_count: i + 1, coupon: coupon.code, price_cents: 0), as: :json
      expect(response.parsed_body).to include('nightly_cents' => nightly, 'subtotal_cents' => nightly * 3, 'guest_count' => i + 1)
    end
    agreed = response.parsed_body
    expect(agreed).to include('discount_cents' => 15_315, 'total_cents' => 137_835)
    expect(coupon.reload.uses).to eq(0)
    post url, params: params.merge(coupon: coupon.code, total_cents: 137_835), as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.sole.quote).to eq(agreed)
    expect(coupon.reload.uses).to eq(0)
  end

  it 'persists tiers including zero and charges the party tier once per night with half-up rounding' do
    post "#{path}/services", params: fields.merge(pricing_mode: 'tiered', guest_rates: [0, 32_005, 42_000, 52_000]), headers: auth, as: :json
    expect(response).to have_http_status(:created)
    coupon = calendar.coupons.create!(code: 'TIER', percentage: 10, usage_limit: 1)
    selected = fields.merge(service_ids: [calendar.services.sole.id], arrival: '2027-04-23', departure: '2027-04-26')
    post "#{url}/quote", params: selected.merge(guest_count: 1), as: :json
    expect(response.parsed_body).to include('nightly_cents' => 0, 'total_cents' => 0)
    post "#{url}/quote", params: selected.merge(guest_count: 1, coupon: coupon.code), as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    post "#{url}/quote", params: selected.merge(guest_count: 2, coupon: coupon.code), as: :json
    agreed = response.parsed_body
    expect(agreed).to include('nightly_cents' => 32_005, 'total_cents' => 86_413, 'discount_cents' => 9602)
    post url, params: selected.stringify_keys.merge(agreed, 'guest_email' => 'stay@example.test', 'guest_name' => 'Guest',
                                                            'request_id' => SecureRandom.uuid), as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.sole.quote).to eq(agreed)
  end

  it 'cannot redeem a coupon on a free night and keeps zero distinct from a missing flat price' do
    coupon = calendar.coupons.create!(code: 'FREE', percentage: 75, usage_limit: 1)
    unit.update!(pricing_mode: 'flat', included_guests: nil, extra_guest_cents: nil, price_cents: 0)
    free = params.merge(total_cents: 0, subtotal_cents: 0)
    post url, params: free.merge(coupon: coupon.code), as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    post url, params: free, as: :json
    expect(response).to have_http_status(:created)
    expect(calendar.events.sole.quote).to include('guest_count' => 4, 'nightly_cents' => 0, 'coupon' => nil)
    expect(coupon.reload.uses).to eq(0)
  end

  it 'rejects stale capacity on a quote and confirmation even when rates have stayed the same' do
    previous = params
    unit.update!(max_guests: 2)
    post "#{url}/quote", params: previous, as: :json
    expect(response).to have_http_status(:conflict)
    post url, params: previous, as: :json
    expect(response).to have_http_status(:conflict)
    post url, params: previous.merge(rate_version: unit.rate_version), as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(calendar.events).to be_empty
  end

  it 'rejects forged totals, missing versions and stale capacity or rates before creating anything' do
    [params.merge(total_cents: 0), params.except(:rate_version), params.merge(subtotal_cents: 0), params.merge(guest_count: 2)].each do |request|
      post url, params: request, as: :json
      expect(response).to have_http_status(:conflict)
    end
    unit.update!(max_guests: 5)
    post url, params: params, as: :json
    expect(response).to have_http_status(:conflict)
    unit.update!(extra_guest_cents: 0)
    post "#{path}/events", params: params.merge(kind: 'appointment', subtotal_cents: 114_150, total_cents: 114_150), headers: auth, as: :json
    expect(response).to have_http_status(:conflict)
    expect(calendar.events).to be_empty
    expect(account.contacts).to be_empty
  end
end
