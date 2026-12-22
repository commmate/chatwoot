class Api::V1::Accounts::Agenda::SubscriptionsController < Api::V1::Accounts::Agenda::BaseController
  before_action :personal_session!

  def show
    render json: subscription.details
  end

  def update
    with_member do |record|
      record.update!(feed_nonce: SecureRandom.urlsafe_base64(32))
      render json: record.details
    end
  end

  def link
    render json: { url: subscription.private_url }
  end

  def destroy
    with_member do |record|
      record.update!(feed_nonce: nil) if record.persisted?
      head :no_content
    end
  end

  def google
    return head :forbidden unless request.xhr? && request.origin == ENV.fetch('FRONTEND_URL').delete_suffix('/')
    return head :service_unavailable unless ::Agenda::GoogleCalendar.configured?

    with_member do |record|
      raise CustomExceptions::Agenda::Unavailable if record.google_calendar?

      ::Agenda::GoogleCalendar.new(record).connect!(params.require(:authorization_code))
      render json: record.details
    end
  rescue ::Agenda::GoogleCalendar::ConnectionError
    head :bad_gateway
  end

  def disconnect
    with_member do |record|
      record.disconnect_google! if record.persisted?
      head :no_content
    end
  end

  private

  def personal_session!
    response.headers['Cache-Control'] = 'private, no-store'
    head :forbidden if authenticate_by_access_token? || Current.account_user.user_id != current_user.id
  end

  def subscription
    ::Agenda::Subscription.find_or_initialize_by(account_user: Current.account_user)
  end

  def with_member
    Current.account_user.with_lock do
      raise Pundit::NotAuthorizedError unless ::Agenda::Subscription.allowed?(Current.account_user)

      record = subscription
      record.lock! if record.persisted?
      yield record
    end
  end
end
