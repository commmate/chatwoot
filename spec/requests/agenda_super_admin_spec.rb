require 'rails_helper'

RSpec.describe 'CommMate Agenda switches in the Community Edition', type: :request do
  let(:account) { create(:account) }
  let(:other) { create(:account) }
  let(:path) { "/super_admin/accounts/#{account.id}" }

  before do
    skip if ChatwootApp.enterprise?
    account.enable_features!('automations', 'api_and_webhooks')
    sign_in(create(:super_admin), scope: :super_admin)
  end

  it 'renders both account controls and reflects their persisted values' do
    account.enable_features!('commmate_booking_messages')
    get "#{path}/edit"
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css('#account_feature_commmate_agenda').key?('checked')).to be(false)
    expect(page.at_css('#account_feature_commmate_booking_messages').key?('checked')).to be(true)
    expect(page.text).to include('Agenda and public booking', 'Local templates and booking automations')
  end

  it 'updates the two switches independently without clearing other flags or affecting another account' do
    baseline = account.enabled_features
    other_baseline = other.enabled_features
    combinations = { '10' => ['commmate_agenda'], '01' => ['commmate_booking_messages'],
                     '11' => %w[commmate_agenda commmate_booking_messages], '00' => [] }
    combinations.each do |bits, keys|
      patch path, params: { account: { name: account.name, feature_commmate_agenda: bits[0], feature_commmate_booking_messages: bits[1] } }
      expect(response).to have_http_status(:redirect)
      expect(account.reload.enabled_features).to eq(baseline.merge(keys.index_with(true)))
      expect(other.reload.enabled_features).to eq(other_baseline)
    end
  end
end
