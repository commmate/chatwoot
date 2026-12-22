class Agenda::Subscription < ApplicationRecord
  belongs_to :account_user
  encrypts :google_refresh_token

  def self.allowed?(member)
    Agenda.available?(member.account) && (member.administrator? || member.permissions.include?('settings_agenda_manage'))
  end

  def self.from_token!(token)
    raise ActiveRecord::RecordNotFound unless token.is_a?(String) && token.bytesize.between?(40, 1024)

    nonce = verifier.verified(token, purpose: :personal_agenda)
    raise ActiveRecord::RecordNotFound if nonce.blank?

    subscription = find_by!(feed_nonce: nonce)
    raise ActiveRecord::RecordNotFound unless allowed?(subscription.account_user)

    subscription
  end

  def self.verifier
    Rails.application.message_verifier('agenda-calendar-subscription')
  end

  def private_url
    raise ActiveRecord::RecordNotFound unless feed_nonce?

    token = self.class.verifier.generate(feed_nonce, purpose: :personal_agenda)
    path = Rails.application.routes.url_helpers.agenda_subscription_path(calendar_token: token)
    "#{ENV.fetch('FRONTEND_URL').delete_suffix('/')}#{path}"
  end

  def details
    { enabled: feed_nonce?, google_connected: google_calendar?, google_error: google_error?, google_synced_at: google_synced_at,
      google_client_id: (ENV.fetch('AGENDA_GOOGLE_CLIENT_ID') if Agenda::GoogleCalendar.configured?) }
  end

  def disconnect_google!
    update!(google_calendar: nil, google_refresh_token: nil, google_events: {}, google_synced_at: nil, google_error: false)
  end
end
