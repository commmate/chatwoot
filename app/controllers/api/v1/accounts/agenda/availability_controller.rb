class Api::V1::Accounts::Agenda::AvailabilityController < Api::V1::Accounts::Agenda::BaseController
  def show
    shifts = ::Agenda::Shift.where(account_user: member).order(:weekday, :opens_at)
    render json: { time_zone: calendar.zone.tzinfo.name, shifts: shifts.map { |row| row.slice(:weekday, :opens_at, :closes_at) } }
  end

  def update
    raise Pundit::NotAuthorizedError if params.keys.intersect?(%w[account_user_id provider_id user_id member_id business_hours service_ids])

    rows = ::Agenda::WorkingHours.validate!(params[:shifts])
    ::Agenda::Calendar.write(Current.account) { ::Agenda::WorkingHours.replace!(member, rows) }
    head :no_content
  end

  private

  def required_permission
    'settings_agents_manage'
  end

  def member
    @member ||= Current.account.account_users.find_by!(user_id: params[:id])
  end
end
