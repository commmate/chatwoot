require 'rails_helper'

RSpec.describe 'Agenda settings and grants', type: :request do
  let(:account) { create(:account, name: 'Estúdio Flores').tap { |record| record.enable_features!('commmate_agenda', 'commmate_booking_messages') } }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:member) { agent.account_users.first }
  let(:calendar) { Agenda::Calendar.create!(account: account, published: true) }
  let(:first) { calendar.services.create!(name: 'Manicure', duration: 30, price_cents: 3500) }
  let(:second) { calendar.services.create!(name: 'Pedicure', duration: 45, price_cents: 4100) }
  let(:account_path) { "/api/v1/accounts/#{account.id}" }
  let(:path) { "#{account_path}/agenda" }
  let(:assignment_path) { "#{path}/agents/#{agent.id}/services" }
  let(:date) { 2.days.from_now.utc.to_date }
  let(:selection) { { date: date.iso8601, service_ids: [first.id, second.id] } }

  before do
    counters = ActiveSupport::Cache::MemoryStore.new
    allow(Rack::Attack.cache.store).to receive(:increment) { |*args, **options| counters.increment(*args, **options) }
  end

  it 'keeps all staff calendar, settings, assignment, agent and automation APIs behind login' do
    %w[calendar settings agents/1/availability stay_messaging events events/contacts events/slots automation_services agents/1/services
       events/1/destination].each do |endpoint|
      get "#{path}/#{endpoint}"
      expect(response).to have_http_status(:unauthorized)
    end
    %w[agents automation_rules].each do |endpoint|
      get "#{account_path}/#{endpoint}"
      expect(response).to have_http_status(:unauthorized)
    end
    %w[events coupons services events/1/review].each do |endpoint|
      post "#{path}/#{endpoint}", params: { name: 'Guest' }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    %w[calendar agents/1/availability business_hours stay_messaging agents/1/services events/1/destination].each do |endpoint|
      put "#{path}/#{endpoint}", params: { service_ids: [] }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    delete "#{path}/events/1"
    expect(response).to have_http_status(:unauthorized)
  end

  it 'gives automation managers only an account-scoped catalog of names and IDs' do
    first
    get "#{path}/automation_services", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    member.update!(access_permissions: ['settings_automation_manage'])
    get "#{path}/automation_services", headers: agent.create_new_auth_token
    expect(response.parsed_body).to eq([{ 'id' => first.id, 'name' => first.name }])
    get "#{path}/settings", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'checks the current permission after grants, role changes and revocation' do
    get "#{path}/calendar", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    member.update!(role: :administrator)
    get "#{path}/settings", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:ok)
    member.update!(role: :agent, access_permissions: ['agenda_manage'])
    get "#{path}/calendar", headers: agent.create_new_auth_token
    expect(response.parsed_body).to include('admin' => false)
    get "#{path}/settings", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    member.update!(access_permissions: [])
    get "#{path}/events", params: { date: date.iso8601 }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'prevents delegated agent managers from elevating their own permission or role' do
    member.update!(access_permissions: ['settings_agents_manage'])
    patch "#{account_path}/agents/#{agent.id}", params: { agent: { access_permissions: ['agenda_manage'] } }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    patch "#{account_path}/agents/#{agent.id}", params: { agent: { role: 'administrator' } }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    expect(member.reload).to be_agent
    expect(member.access_permissions).to eq(['settings_agents_manage'])
  end

  it 'limits Manage Agents to assignment data and never grants a role by assigning services' do
    member.update!(access_permissions: ['settings_agents_manage'])
    put assignment_path, params: selection.merge(access_permissions: ['agenda_manage']), headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    get assignment_path, headers: agent.create_new_auth_token
    expect(response.parsed_body['services'].first.keys).to match_array(%w[id name assigned])
    expect(response.parsed_body['member']['enabled']).to be(false)
    expect(member.reload.access_permissions).to eq(['settings_agents_manage'])
    expect(calendar.bookable_services).to be_empty
    %w[settings calendar].each do |endpoint|
      get "#{path}/#{endpoint}", headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'lets Manage Agenda configure the catalog but never change agent hours or assignments' do
    member.update!(access_permissions: ['settings_agenda_manage'])
    provider = admin.account_users.first
    first.account_users = [provider]
    auth = agent.create_new_auth_token
    get "#{path}/settings", headers: auth
    expect(response.parsed_body).to include('manage_agents' => false)
    patch "#{path}/services/#{first.id}", params: { duration: 20, price_cents: nil }, headers: auth, as: :json
    expect(response).to have_http_status(:no_content)
    put "#{path}/agents/#{provider.user_id}/availability", params: { shifts: [] }, headers: auth, as: :json
    expect(response).to have_http_status(:unauthorized)
    put assignment_path, params: selection, headers: auth, as: :json
    expect(response).to have_http_status(:unauthorized)
    patch "#{path}/services/#{first.id}", params: { provider_ids: [member.id] }, headers: auth, as: :json
    expect(response).to have_http_status(:unauthorized)
    delete "#{path}/services/#{first.id}", headers: auth
    expect(response).to have_http_status(:unauthorized)
    expect(first.reload.account_users).to eq([provider])
  end

  it 'refuses direct self-assignment by calendar-only agents' do
    member.update!(access_permissions: ['agenda_manage'])
    put assignment_path, params: selection, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(first.account_users).to be_empty
  end

  it 'maps multiple services from the agent editor and withdraws public times when the grant is removed' do
    member.update!(access_permissions: ['agenda_manage'])
    Agenda::Shift.create!(account_user: member, weekday: date.wday, opens_at: '08:00', closes_at: '09:15')
    put assignment_path, params: selection, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    expect(calendar.bookable_services.ids).to match_array(selection[:service_ids])
    get "/book/#{calendar.public_id}/slots", params: selection
    expect(response.parsed_body[date.iso8601].size).to eq(1)
    member.update!(access_permissions: [])
    get "/book/#{calendar.public_id}/slots", params: selection
    expect(response).to have_http_status(:not_found)
    expect(calendar.bookable_services).to be_empty
    put assignment_path, params: { service_ids: [] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    expect(Agenda::Assignment.where(account_user: member)).to be_empty
  end

  it 'rejects foreign members and services while keeping the previous assignment' do
    other = create(:account)
    foreign_agent = create(:user, account: other)
    foreign_service = Agenda::Calendar.create!(account: other).services.create!(name: 'Foreign', duration: 30, price_cents: 20)
    first.account_users = [member]
    put assignment_path, params: { service_ids: [foreign_service.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    expect(first.reload.account_users).to eq([member])
    put "#{path}/agents/#{foreign_agent.id}/services", params: selection, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'allows a single staff resolution of an unlinked booking only within an accessible, verified conversation' do
    member.update!(access_permissions: ['agenda_manage'])
    event = calendar.events.create!(kind: 'appointment', title: 'Call', account_user: member, guest_name: 'Test',
                                    starts_at: 1.hour.from_now, ends_at: 2.hours.from_now)
    inbox = create(:channel_api, account: account, webhook_url: nil).inbox
    conversation = create(:conversation, account: account, inbox: inbox, assignee: agent)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: conversation.contact)
    endpoint = "#{path}/events/#{event.id}/destination"
    auth = agent.create_new_auth_token
    attributes = { number: conversation.display_id }
    get endpoint, params: attributes, headers: auth
    expect(response).to have_http_status(:not_found)
    create(:inbox_member, user: agent, inbox: inbox)
    put endpoint, params: attributes, headers: auth, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    conversation.contact_inbox.update!(hmac_verified: true)
    get endpoint, params: attributes, headers: auth
    expect(response.parsed_body).to include('name' => conversation.contact.name, 'inbox' => inbox.name)
    expect(event.reload.conversation_id).to be_nil
    put endpoint, params: attributes, headers: auth, as: :json
    expect(event.reload.conversation).to eq(conversation)
    expect(event.contact).to eq(conversation.contact)
    expect(event.linked_by).to eq(member)
  end

  it 'suggests a normalized address, retains old links, and deactivates every alias together' do
    get "#{path}/settings", headers: admin.create_new_auth_token
    expect(response.parsed_body['slug']).to eq('estudio-flores')
    put "#{path}/calendar", params: { slug: 'Flores & Cia', published: true }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    put "#{path}/calendar", params: { slug: 'Flores Nails' }, headers: admin.create_new_auth_token, as: :json
    get "#{path}/settings", headers: admin.create_new_auth_token
    expect(response.parsed_body['booking_path']).to eq('/book/flores-nails')
    paths = ['flores-cia', 'flores-nails', Agenda::Calendar.find_by!(account: account).public_id]
    paths.each do |slug|
      get "/book/#{slug}"
      expect(response).to have_http_status(:ok)
    end
    put "#{path}/calendar", params: { published: false }, headers: admin.create_new_auth_token, as: :json
    paths.each do |slug|
      get "/book/#{slug}"
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'protects reserved addresses and another tenant’s current and historical addresses' do
    other = Agenda::Calendar.create!(account: create(:account))
    other.booking_links.create!(slug: 'flowers', current: false)
    other.booking_links.create!(slug: 'studio')
    calendar.booking_links.create!(slug: 'original')
    ['a', 'settings', 'Book', 'FLOWERS', 'studio', other.public_id].each do |slug|
      put "#{path}/calendar", params: { slug: slug, published: false }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'invalid_slug')
    end
    expect(calendar.reload).to be_published
    expect(calendar.booking_links.find_by!(current: true).slug).to eq('original')
  end
end
