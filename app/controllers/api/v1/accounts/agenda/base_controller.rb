class Api::V1::Accounts::Agenda::BaseController < Api::V1::Accounts::BaseController
  before_action :require_feature
  before_action :require_permission
  wrap_parameters format: []

  rescue_from ArgumentError, Date::Error do
    head :unprocessable_entity
  end

  rescue_from CustomExceptions::Agenda::Unavailable do
    head :conflict
  end

  private

  def require_feature
    head :not_found unless ::Agenda.available?(Current.account)
  end

  def require_messaging
    head :not_found unless ::Agenda.messaging?(Current.account)
  end

  def require_permission
    raise Pundit::NotAuthorizedError unless permitted?(required_permission)
  end

  def required_permission
    'settings_agenda_manage'
  end

  def permitted?(permission)
    Current.account_user && (admin? || Current.account_user.permissions.include?(permission))
  end

  def calendar
    @calendar ||= ::Agenda::Calendar.for_account(Current.account)
  end

  def admin?
    Current.account_user.administrator?
  end

  def providers
    admin? ? Current.account.account_users : Current.account.account_users.where(id: Current.account_user.id)
  end
end
