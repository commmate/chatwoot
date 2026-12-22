require 'rails_helper'

RSpec.describe 'Agenda concurrent booking', type: :request do
  # Each request must see committed setup and use its own PostgreSQL connection.
  self.use_transactional_tests = false

  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:agent) { create(:user, account: account) }
  let(:calendar) { Agenda::Calendar.create!(account: account, published: true) }
  let(:provider) { agent.account_users.first }
  let(:service) { calendar.services.create!(name: 'Manicure', duration: 30, price_cents: 1050, account_users: [provider]) }
  let(:coupon) { calendar.coupons.create!(code: 'LAST', percentage: 10, usage_limit: 1) }
  let(:start) { 2.days.from_now.utc.change(hour: 9) }

  before do
    provider.update!(access_permissions: ['agenda_manage'])
    Agenda::Shift.create!(account_user: provider, weekday: start.wday, opens_at: '09:00', closes_at: '12:00')
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
  end

  after do
    perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
      account.contacts.destroy_all
      account.destroy!
      agent.destroy!
    end
  end

  it 'allows only one of two overlapping appointments' do
    service.update!(duration: 90)
    expect(race([start, start + 1.hour], duration: 90)).to contain_exactly(201, 409)
    expect(calendar.events.count).to eq(1)
  end

  it 'allows only one use of the last coupon even across two free times' do
    expect(race([start, start + 1.hour], coupon: coupon.code, total_cents: 945)).to contain_exactly(201, 422)
    expect(coupon.reload.uses).to eq(1)
    expect(calendar.events.count).to eq(1)
  end

  it 'links concurrent independent bookings to one contact for the same phone' do
    expect(race([start, start + 1.hour], guest_email: nil, guest_phone: '+1 202 555 0102')).to eq([201, 201])
    expect(calendar.events.pluck(:contact_id).uniq).to eq([account.contacts.sole.id])
  end

  it 'links concurrent independent bookings to one normalized email' do
    expect(race([start, start + 1.hour])).to eq([201, 201])
    expect(calendar.events.pluck(:contact_id).uniq).to eq([account.contacts.sole.id])
  end

  it 'atomically reserves one unit across concurrent multi-night requests' do
    listing = calendar.services.create!(name: 'Cabin', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00', pricing_mode: 'tiered',
                                        guest_rates: [525, 625, 775, 1000])
    stay = { guest_count: 1, rate_version: listing.rate_version,
             service_ids: [listing.id], duration: nil, arrival: start.to_date.iso8601, departure: (start.to_date + 2).iso8601,
             nights: 2, check_in: '15:00', check_out: '11:00' }
    expect(race([start, start], **stay)).to contain_exactly(201, 409)
    expect(calendar.events.sole.stay_service_id).to eq(listing.id)
  end

  it 'confirms only one hold with the last coupon even when reviewers race and retry' do
    listing = calendar.services.create!(name: 'Bay', stay: true, max_guests: 2, check_in: '15:00', check_out: '11:00', price_cents: 1050)
    data = { guest_count: 1, rate_version: listing.rate_version, service_ids: [listing.id], nights: 1, check_in: '15:00', check_out: '11:00',
             guest_email: 'guest@example.org', guest_name: 'Synthetic', currency: 'BRL', subtotal_cents: 1050, total_cents: 945, coupon: coupon.code }
    2.times do |index|
      day = start.to_date + index
      post "/book/#{calendar.public_id}", params: data.merge(arrival: day.iso8601, departure: (day + 1).iso8601, request_id: SecureRandom.uuid),
                                          as: :json
      expect(response).to have_http_status(:created)
    end
    expect(coupon.reload.uses).to eq(0)
    expect(calendar.events.pluck(:kind)).to eq(%w[stay_request stay_request])
    ids = calendar.events.ids
    gate = Queue.new
    threads = (ids + ids).map do |id|
      Thread.new do
        gate.pop
        Agenda::Calendar.write(account) do |record|
          Agenda::StayReview.new(record.events.lock.find(id)).decide!(decision: 'confirm', channels_checked: true)
        end
        :ok
      rescue CustomExceptions::Agenda::Unavailable, CustomExceptions::Agenda::InvalidCoupon
        :conflict
      end
    end
    gate.close
    expect(threads.map(&:value).tally).to eq(ok: 1, conflict: 3)
    expect(coupon.reload.uses).to eq(1)
    expect(calendar.events.pluck(:kind)).to contain_exactly('appointment', 'stay_request')
    expect(Agenda::StayNotice.where(calendar: calendar, stage: 'confirmation').count).to eq(1)
  end

  def race(times, **extra)
    path = "/book/#{calendar.public_id}"
    attributes = { guest_name: 'Test', guest_email: 'guest@example.org', service_ids: [service.id],
                   duration: 30, currency: 'BRL', subtotal_cents: 1050, total_cents: 1050 }.merge(extra)
    ready = Queue.new
    gate = Queue.new
    threads = times.map do |time|
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        ready << true
        gate.pop
        session.post(path, params: attributes.merge(starts_at: time.iso8601, request_id: SecureRandom.uuid), as: :json)
        session.response.status
      end
    end
    times.each { ready.pop }
    gate.close
    threads.map(&:value)
  end

  it 'allocates concurrent bookings at the same time to two distinct available providers' do
    second = create(:account_user, user: create(:user), account: account, role: :administrator)
    service.account_users << second
    Agenda::Shift.create!(account_user: second, weekday: start.wday, opens_at: '09:00', closes_at: '12:00')
    expect(race([start, start], provider_key: 'any')).to eq([201, 201])
    expect(calendar.events.pluck(:account_user_id)).to contain_exactly(provider.id, second.id)
  ensure
    second&.user&.destroy!
  end
end
