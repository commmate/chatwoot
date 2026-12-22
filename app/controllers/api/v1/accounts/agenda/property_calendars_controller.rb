class Api::V1::Accounts::Agenda::PropertyCalendarsController < Api::V1::Accounts::Agenda::BaseController
  before_action :protect_settings
  rate_limit to: 12, within: 1.minute, only: [:connect, :refresh], store: Rack::Attack.cache.store

  def index
    property = listing(calendar)
    feeds = ::Agenda::PropertyCalendar.where(service: property).index_by(&:provider)
    local = calendar.events.where(stay_service: property).where('ends_at > ?', Time.current).select(:starts_at, :ends_at, :quote).to_a
    sources = ::Agenda::PropertySource::PROVIDERS.map do |name|
      (feeds[name] || ::Agenda::PropertyCalendar.new(provider: name, service: property)).details(local)
    end
    render json: { sources: sources, demo: ::Agenda::PropertySource.demo?, encryption: Chatwoot.encryption_configured? }
  end

  def connect
    demo = ::Agenda::PropertySource.demo?
    url = params.permit(:source_url)[:source_url]
    if demo
      raise ArgumentError unless params[:sample] == true && url.nil?
    else
      return head :service_unavailable unless Chatwoot.encryption_configured?

      raise ArgumentError unless ::Agenda::PropertySource.valid?(params[:provider], url)
    end
    change do |scope|
      feed = scope.first_or_initialize
      feed.assign_attributes(source_url: url, sample: demo, refresh_id: nil, failure: nil)
      feed.request_refresh!
    end
  end

  def remove
    change { |scope| scope.first!.destroy! }
  end

  def refresh
    change { |scope| scope.first!.request_refresh! }
  end

  private

  def protect_settings
    response.headers['Cache-Control'] = 'private, no-store'
    raise Pundit::NotAuthorizedError if authenticate_by_access_token? || Current.account_user.user_id != current_user.id
  end

  def listing(record)
    record.services.where(stay: true).find(params[:service_id])
  end

  def change
    raise ActiveRecord::RecordNotFound unless ::Agenda::PropertySource::PROVIDERS.include?(params[:provider])

    ::Agenda::Calendar.write(Current.account) do |record|
      yield ::Agenda::PropertyCalendar.lock.where(service: listing(record), provider: params[:provider])
    end
    head :no_content
  end
end
