class Api::V1::Accounts::Agenda::AutomationServicesController < Api::V1::Accounts::Agenda::BaseController
  before_action :require_messaging

  def index
    render json: calendar.services.order(:name).select(:id, :name)
  end

  private

  def required_permission
    'settings_automation_manage'
  end
end
