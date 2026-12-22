class Agenda::GoogleCalendar
  class ConnectionError < StandardError; end

  SCOPE = 'https://www.googleapis.com/auth/calendar.app.created'.freeze
  API = 'https://www.googleapis.com/calendar/v3/calendars'.freeze

  def self.configured?
    Chatwoot.encryption_configured? && ENV['AGENDA_GOOGLE_CLIENT_ID'].present? && ENV['AGENDA_GOOGLE_CLIENT_SECRET'].present?
  end

  def initialize(subscription)
    @subscription = subscription
    @member = subscription.account_user
    @calendar = Agenda::PersonalCalendar.new(@member)
  end

  def connect!(code)
    authorize!
    @token = client.auth_code.get_token(code, redirect_uri: ENV.fetch('FRONTEND_URL').delete_suffix('/'))
    raise ConnectionError unless @token.refresh_token.present? && @token.params['scope'].to_s.split.include?(SCOPE)

    calendar = @token.post(API, body: { summary: 'Agenda', timeZone: 'UTC' }.to_json, headers: headers).parsed
    @subscription.update!(google_calendar: calendar.fetch('id'), google_refresh_token: @token.refresh_token)
  rescue OAuth2::Error, Faraday::Error, KeyError
    raise ConnectionError, cause: nil
  end

  # Synchronize only the app-created secondary calendar. Keep an opaque list of
  # exported event keys so cancellation and reassignment remove prior copies.
  def sync!
    authorize!
    @token = OAuth2::AccessToken.new(client, nil, refresh_token: @subscription.google_refresh_token).refresh!
    previous = @subscription.google_events
    current = sync_events(previous)
    (previous.keys - current.keys).each { |id| remove(id) }
    @subscription.update!(google_events: current, google_synced_at: Time.current, google_error: false)
  rescue OAuth2::Error, Faraday::Error
    raise ConnectionError, cause: nil
  end

  private

  def sync_events(previous)
    current = {}
    @calendar.appointments.find_each do |event|
      id = @calendar.uid(event)
      current[id] = [event.starts_at.iso8601, event.ends_at.iso8601, @calendar.title]
      next if previous[id] == current[id]

      publish(id, current[id], previous.key?(id))
    end
    current
  end

  def authorize!
    raise ConnectionError unless self.class.configured? && Agenda::Subscription.allowed?(@member)
  end

  def client
    @client ||= OAuth2::Client.new(ENV.fetch('AGENDA_GOOGLE_CLIENT_ID'), ENV.fetch('AGENDA_GOOGLE_CLIENT_SECRET'),
                                   site: 'https://oauth2.googleapis.com', token_url: '/token', auth_scheme: :request_body,
                                   connection_opts: { request: { timeout: 10, open_timeout: 5 } })
  end

  def events_url
    "#{API}/#{ERB::Util.url_encode(@subscription.google_calendar)}/events"
  end

  def headers
    { 'Content-Type' => 'application/json' }
  end

  def publish(id, times, existing)
    from, to, title = times
    body = { summary: title, visibility: 'private', start: { dateTime: from }, end: { dateTime: to } }
    return replace(id, body) if existing

    @token.post(events_url, body: body.merge(id: id).to_json, headers: headers)
  rescue OAuth2::Error => e
    # The previous insert may have succeeded before a network timeout.
    raise unless e.response.status == 409

    replace(id, body)
  end

  def replace(id, body)
    @token.put("#{events_url}/#{id}", body: body.to_json, headers: headers)
  end

  def remove(id)
    @token.delete("#{events_url}/#{id}")
  rescue OAuth2::Error => e
    raise unless [404, 410].include?(e.response.status)
  end
end
