class Api::V1::Accounts::Agenda::MessageTemplatesController < Api::V1::Accounts::Agenda::BaseController
  rescue_from ActiveRecord::RecordNotUnique, ActiveRecord::StaleObjectError, with: :conflict

  def index
    render json: { templates: templates.order(:name).map(&:details),
                   labels: Current.account.labels.campaign_labels.order(:title).select(:id, :title) }
  end

  def create
    render json: templates.create!(attributes).details, status: :created
  end

  def update
    template = templates.find(params[:id])
    template.update!(attributes.merge(lock_version: params.require(:lock_version)))
    render json: template.details
  end

  def destroy
    template = templates.find(params[:id])
    template.lock_version = params.require(:lock_version)
    template.destroy!
    head :no_content
  end

  private

  def require_feature
    head :not_found unless ::Agenda.templates?(Current.account) && Current.account.feature_enabled?('automations')
  end

  def required_permission
    'settings_automation_manage'
  end

  def attributes
    params.permit(:purpose, :name, :body, :review_url, :label_id)
  end

  def templates
    ::Agenda::MessageTemplate.where(account: Current.account)
  end

  def conflict
    head :conflict
  end
end
