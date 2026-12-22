require 'rails_helper'

RSpec.describe 'CommMate Agenda release controls and local templates', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:member) { admin.account_users.first }
  let(:headers) { admin.create_new_auth_token }
  let(:calendar) { Agenda::Calendar.create!(account: account, published: true) }
  let(:path) { "/api/v1/accounts/#{account.id}/agenda" }
  let(:url) { "/book/#{calendar.public_id}" }
  let(:label) { create(:label, account: account, available_for_campaigns: true) }
  let(:contact) { create(:contact, :with_email, account: account) }
  let(:inbox) { create(:channel_api, account: account, webhook_url: 'https://inbox.example.test/hook').reload.inbox }
  let(:conversation) { create(:conversation, account: account, contact: contact, inbox: inbox) }
  let(:template) { { name: 'Review', body: 'Thank you', purpose: 'review', review_url: 'https://maps.app.goo.gl/example', label_id: label.id } }
  let(:event) do
    calendar.events.create!(kind: 'appointment', title: 'Sample', account_user: member, contact: contact, request_id: SecureRandom.uuid,
                            starts_at: 1.day.from_now, ends_at: 1.day.from_now + 30.minutes)
  end

  before do
    account.enable_features!('automations')
    allow(Rack::Attack.cache.store).to receive(:increment).and_return(1)
  end

  it 'defaults off, protects direct access and keeps ordinary account automations available' do
    expect(Agenda.available?(account)).to be(false)
    expect(Agenda.templates?(account)).to be(false)
    get url
    expect(response).to have_http_status(:not_found)
    get "#{path}/settings", headers: headers
    expect(response).to have_http_status(:not_found)
    account.enable_features!('commmate_agenda')
    get url
    expect(response).to have_http_status(:ok)
    get "#{path}/message_templates", headers: headers
    expect(response).to have_http_status(:not_found)
    get "#{path}/automation_services", headers: headers
    expect(response).to have_http_status(:not_found)
  end

  it 'closes both the friendly page and its aliases when the account loses Agenda' do
    account.enable_features!('commmate_agenda', 'commmate_booking_messages')
    Agenda::BookingLink.select!(calendar, 'demo-first')
    Agenda::BookingLink.select!(calendar, 'demo-current')
    pages = [url, '/book/demo-first', '/book/demo-current']
    pages.each do |address|
      get address
      expect(response).to have_http_status(:ok)
    end
    account.disable_features!('commmate_agenda')
    get "#{path}/message_templates", headers: headers
    expect(response).to have_http_status(:ok)
    pages.product(['', '/providers', '/nights', '/slots', '/manage', '/manage/details', '/manage/slots']).each do |base, suffix|
      get base + suffix
      expect(response).to have_http_status(:not_found)
    end
    [url, "#{url}/quote", "#{url}/manage"].each do |address|
      post address, params: {}, as: :json
      expect(response).to have_http_status(:not_found)
    end
    expect(calendar.events).to be_empty
  end

  context 'with both features' do
    before do
      account.enable_features!('commmate_agenda', 'commmate_booking_messages')
      conversation.contact_inbox.update!(hmac_verified: true)
      create(:message, account: account, conversation: conversation, inbox: inbox, sender: contact)
      contact.add_labels([label.title])
    end

    it 'scopes templates to account and Manage Automation and rejects malformed review links' do
      user = create(:user, account: account)
      get "#{path}/message_templates", headers: user.create_new_auth_token
      expect(response).to have_http_status(:unauthorized).or have_http_status(:forbidden)
      post "#{path}/message_templates", params: template.merge(review_url: 'javascript:alert(1)'), as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      post "#{path}/message_templates", params: template, as: :json, headers: headers
      expect(response).to have_http_status(:created)
      id = response.parsed_body['id']
      patch "#{path}/message_templates/#{id}", params: { body: 'Your review', lock_version: 0 }, as: :json, headers: headers
      expect(response).to have_http_status(:ok)
      other = create(:account)
      foreign = Agenda::MessageTemplate.create!(account: other, name: 'Review', body: 'Hello', purpose: 'confirmation')
      delete "#{path}/message_templates/#{foreign.id}", params: { lock_version: 0 }, as: :json, headers: headers
      expect(response).to have_http_status(:not_found)
      delete "#{path}/message_templates/#{id}", params: { lock_version: 1 }, as: :json, headers: headers
      expect(response).to have_http_status(:no_content)
    end

    it 'requires explicit completion, review selection and recipient authorization, once only' do
      local = Agenda::MessageTemplate.create!(template.merge(account: account))
      root = "#{path}/events/#{event.id}"
      post "#{root}/complete", headers: headers
      expect(response).to have_http_status(:conflict)
      Agenda::Destination.new(event, member).link!(conversation)
      travel_to event.ends_at
      post "#{root}/complete", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(conversation.messages.outgoing).to be_empty
      get "#{root}/review_options", headers: headers
      expect(response.parsed_body.fetch('templates').sole['content']).to eq(local.text)
      payload = { revision: response.parsed_body['revision'], template_id: local.id, version: local.lock_version }
      post "#{root}/send_review", params: payload, as: :json, headers: headers
      expect(response).to have_http_status(:created)
      post "#{root}/send_review", params: payload, as: :json, headers: headers
      expect(response).to have_http_status(:conflict)
      expect(conversation.messages.outgoing.sole.content).to eq(local.text)
    end

    it 'releases a skipped confirmation once on first verification and blocks private access after disabling the switch' do
      local = Agenda::MessageTemplate.create!(account: account, name: 'Confirmed', body: 'Your appointment', purpose: 'confirmation')
      filters = [{ attribute_key: 'labels', filter_operator: 'equal_to', values: [label.id], query_operator: 'and' },
                 { attribute_key: 'agenda_origin', filter_operator: 'equal_to', values: ['public'] }]
      rule = create(:automation_rule, account: account, event_name: 'agenda_booking_created', conditions: filters,
                                      actions: [{ action_name: 'send_message', action_params: [local.text] }])
      travel 1.minute
      Agenda::DeliveryJob.perform_now(event.id, rule.id, event.booked_at)
      expect(event.deliveries.sole.skip_reason).to eq('unlinked')
      travel 2.hours
      perform_enqueued_jobs(only: Agenda::DeliveryJob) do
        put "#{path}/events/#{event.id}/destination", params: { number: conversation.reload.display_id }, headers: headers, as: :json
        expect(response).to have_http_status(:ok)
        Agenda::SweepJob.perform_now
      end
      message = conversation.messages.outgoing.sole
      expect(message.content).to eq(local.text)
      text = Agenda::ManagementMessage.new(message).render(message.content)
      token = URI.parse(text.split.last).fragment
      expect(Agenda::ManagementLink.resolve!(calendar.reload, token)).to eq(event)
      account.disable_features!('commmate_booking_messages')
      expect { Agenda::ManagementLink.resolve!(calendar.reload, token) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(Agenda::Automation.new(rule.reload).due_events).to be_empty
      get url
      expect(response).to have_http_status(:ok)
    end
  end
end
