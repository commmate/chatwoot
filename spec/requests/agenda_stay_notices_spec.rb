require 'rails_helper'

RSpec.describe 'Agenda stay notices', type: :request do
  let(:account) { create(:account).tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:channel) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false, provider: 'whatsapp_cloud') }
  let(:inbox) { channel.inbox }
  let(:label) { create(:label, account: account, available_for_campaigns: true) }
  let(:client) { create(:contact, account: account, phone_number: '+12025550123') }
  let(:thread) do
    identity = create(:contact_inbox, contact: client, inbox: inbox, source_id: '12025550123')
    create(:conversation, account: account, contact: client, inbox: inbox, contact_inbox: identity)
  end
  let(:provider) { instance_double(Whatsapp::Providers::WhatsappCloudService, last_error: nil) }
  let(:recorded) { [] }
  let!(:calendar) { Agenda::Calendar.create!(account: account, published: true, time_zone: 'America/New_York') }
  let(:auth) { create(:user, :administrator, account: account).create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:url) { "/book/#{calendar.public_id}" }
  let(:unit) { calendar.services.create!(name: 'Seaview', stay: true, max_guests: 4, check_in: '15:00', check_out: '11:00', price_cents: 25_005) }
  let(:params) do
    { arrival: '2027-03-13', departure: '2027-03-15', check_in: '15:00', check_out: '11:00', nights: 2, currency: 'BRL',
      service_ids: [unit.id], guest_count: 2, rate_version: unit.rate_version,
      subtotal_cents: 50_010, total_cents: 50_010, guest_name: 'Visitor',
      guest_phone: client.phone_number, whatsapp_consent: true, request_id: SecureRandom.uuid }
  end

  around { |example| travel_to(Time.utc(2027, 2, 1)) { example.run } }

  before do
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
    create(:message, account: account, conversation: thread, sender: client, inbox: inbox, message_type: :incoming)
    client.add_labels([label.title])
    put "#{path}/stay_messaging", params: { inbox_id: inbox.id, label_id: label.id }, headers: auth, as: :json
    allow(Whatsapp::Providers::WhatsappCloudService).to receive(:new).and_return(provider)
    allow(provider).to receive(:send_message) do |number, message|
      recorded << [number, message.content]
      SecureRandom.uuid
    end
  end

  it 'uses the configured inbox without linking a private conversation' do
    post url, params: params, as: :json
    event = calendar.events.sole
    expect(event.conversation).to be_nil
    get "#{path}/stay_messaging", headers: auth
    expect(response.parsed_body['settings']).to eq('inbox_id' => inbox.id, 'label_id' => label.id)
  end

  it 'delivers each stage only once without granting management access' do
    post url, params: params, as: :json
    event = calendar.events.sole
    %w[receipt confirmation].each do |stage|
      if stage == 'confirmation'
        attributes = { decision: 'confirm', channels_checked: true }
        2.times { post "#{path}/events/#{event.id}/review", params: attributes, headers: auth, as: :json }
        expect(response).to have_http_status(:conflict)
      end
      notice = event.stay_notices.find_by!(stage: stage)
      expect(notice.skip_reason).to be_nil
      2.times { Agenda::StayNoticeJob.perform_now(notice.id) }
      message = notice.reload.message
      2.times { Whatsapp::SendOnWhatsappService.new(message: message.reload).perform }
      expect(notice.reload.details[:state]).to eq('sent')
    end
    expect(recorded.map(&:first)).to eq(%w[12025550123 12025550123])
    expect(recorded.map(&:last)).to eq([I18n.t('agenda.stay_receipt', locale: :en), I18n.t('agenda.stay_confirmation', locale: :en)])
    expect(thread.messages.outgoing.count).to eq(2)
  end

  it 'does not notify an unsubscribed contact or a contact in another account' do
    client.update_labels([])
    post url, params: params, as: :json
    expect(calendar.events.sole.stay_notices.sole.skip_reason).to eq('subscription')
    other = create(:account)
    put "#{path}/stay_messaging", params: { inbox_id: inbox.id, label_id: create(:label, account: other).id }, headers: auth, as: :json
    expect(response).to have_http_status(:not_found)
    expect(recorded).to be_empty
  end

  it 'suppresses stale receipts on final dispatch' do
    post url, params: params, as: :json
    notice = calendar.events.sole.stay_notices.sole
    Agenda::StayNoticeJob.perform_now(notice.id)
    Agenda::StayReview.new(calendar.events.sole).decide!(decision: 'decline')
    Whatsapp::SendOnWhatsappService.new(message: notice.reload.message).perform
    expect(notice.reload.skip_reason).to eq('changed')
    expect(recorded).to be_empty
  end

  it 'blocks delivery if consent is missing or the original contact changes after enqueue' do
    post url, params: params.except(:whatsapp_consent), as: :json
    expect(calendar.events.sole.stay_notices.sole.skip_reason).to eq('consent')
    post url, params: params.merge(request_id: SecureRandom.uuid, arrival: '2027-03-15', departure: '2027-03-17'), as: :json
    notice = calendar.events.last.stay_notices.sole
    Agenda::StayNoticeJob.perform_now(notice.id)
    client.update!(phone_number: '+12025550124')
    Whatsapp::SendOnWhatsappService.new(message: notice.reload.message).perform
    expect(notice.reload.skip_reason).to eq('recipient')
    expect(recorded).to be_empty
  end

  it 'requires an approved fixed utility template outside the reply window, and checks it again on dispatch' do
    template = { name: 'receipt', category: 'UTILITY', language: 'en_US', status: 'APPROVED',
                 components: [{ type: 'BODY', text: 'Request received' }] }
    channel.update!(message_templates: [template])
    get "#{path}/stay_messaging", headers: auth
    key = response.parsed_body.fetch('inboxes').sole.fetch('templates').sole.fetch('key')
    put "#{path}/stay_messaging", params: { inbox_id: inbox.id, label_id: label.id, receipt: key }, headers: auth, as: :json
    travel 2.days
    post url, params: params, as: :json
    event = calendar.events.sole
    notice = event.stay_notices.sole
    Agenda::StayNoticeJob.perform_now(notice.id)
    allow(provider).to receive(:send_template) do |number, payload, _|
      recorded << [number, payload[:name]]
      SecureRandom.uuid
    end
    Whatsapp::SendOnWhatsappService.new(message: notice.reload.message).perform
    expect(recorded).to eq([%w[12025550123 receipt]])
    Agenda::StayReview.new(event.reload).decide!(decision: 'confirm', channels_checked: true)
    expect(event.stay_notices.find_by!(stage: 'confirmation').skip_reason).to eq('template')
  end
end
