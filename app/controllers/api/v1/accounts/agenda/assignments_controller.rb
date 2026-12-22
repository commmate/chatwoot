class Api::V1::Accounts::Agenda::AssignmentsController < Api::V1::Accounts::Agenda::BaseController
  before_action :load_member

  def show
    assigned = ::Agenda::Assignment.where(account_user: @member).pluck(:service_id)
    services = calendar.services.appointments.order(:name).map do |service|
      { id: service.id, name: service.name, assigned: assigned.include?(service.id) }
    end
    render json: { member: { user_id: @member.user_id, name: @member.user.name, enabled: ::Agenda.enabled?(@member) },
                   services: services }
  end

  def update
    ids = params.permit(service_ids: [])[:service_ids]
    raise ArgumentError unless ids.is_a?(Array)

    ::Agenda::Calendar.write(Current.account) do |record|
      services = record.services.appointments.find(ids.uniq)
      assignments = ::Agenda::Assignment.where(account_user: @member)
      assignments.where.not(service: services).delete_all
      services.each { |service| assignments.find_or_create_by!(service: service) }
    end
    head :no_content
  end

  private

  def required_permission
    'settings_agents_manage'
  end

  def load_member
    @member = Current.account.account_users.find_by!(user_id: params[:id])
  end
end
