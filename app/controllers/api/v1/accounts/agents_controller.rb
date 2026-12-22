class Api::V1::Accounts::AgentsController < Api::V1::Accounts::BaseController
  before_action :fetch_agent, except: [:create, :index, :bulk_create]
  before_action :check_authorization
  before_action :protect_own_permissions!, only: [:create, :update]

  def index
    @agents = agents
  end

  def create
    permitted = agent_params
    builder = AgentBuilder.new(
      email: permitted['email'],
      name: permitted['name'],
      role: permitted['role'],
      availability: permitted['availability'],
      auto_offline: permitted['auto_offline'],
      access_permissions: permitted['access_permissions'],
      inviter: current_user,
      account: Current.account
    )

    @agent = builder.perform
  rescue AgentBuilder::LimitExceededError => e
    render_payment_required(e.message)
  end

  def update
    @agent.update!(agent_params.slice(:name).compact)
    @agent.current_account_user.update!(agent_params.slice(*account_user_attributes).compact)
  end

  def destroy
    @agent.current_account_user.destroy!
    delete_user_record(@agent)
    head :ok
  end

  def bulk_create
    emails = params[:emails]

    bulk_create_agents(emails)
    # This endpoint is used to bulk create agents during onboarding
    # onboarding_step key in present in Current account custom attributes, since this is a one time operation
    clear_onboarding_step
    head :ok
  rescue AgentBuilder::LimitExceededError => e
    render_payment_required(e.message)
  end

  private

  # A delegated manager cannot elevate their own permissions or create an administrator.
  def protect_own_permissions!
    return if Current.account_user.administrator?

    member = @agent&.current_account_user || AccountUser.new
    attributes = agent_params
    raise Pundit::NotAuthorizedError if attributes.fetch(:role, member.role) != member.role

    return unless member == Current.account_user

    requested = attributes.fetch(:access_permissions, member.access_permissions)
    raise Pundit::NotAuthorizedError if requested.sort != member.access_permissions.sort
  end

  def check_authorization
    super(User)
  end

  def fetch_agent
    @agent = agents.find(params[:id])
  end

  def account_user_attributes
    # CommMate: Include access_permissions for per-user permission management
    [:role, :availability, :auto_offline, :access_permissions]
  end

  def allowed_agent_params
    # CommMate: Include access_permissions for per-user permission management
    [:name, :email, :role, :availability, :auto_offline, { access_permissions: [] }]
  end

  def agent_params
    params.require(:agent).permit(*allowed_agent_params)
  end

  def agents
    @agents ||= Current.account.users.order_by_full_name.includes(:account_users, { avatar_attachment: [:blob] })
  end

  def bulk_create_agents(emails)
    email_limit_error = nil

    Current.account.with_lock do
      raise AgentBuilder::LimitExceededError if emails.count > available_agent_count

      emails.each do |email|
        create_agent_from_email(email)
      rescue CustomExceptions::Account::EmailLimitExceeded => e
        email_limit_error = e
      end
    end

    raise email_limit_error if email_limit_error
  end

  def create_agent_from_email(email)
    builder = AgentBuilder.new(
      email: email,
      name: email.split('@').first,
      inviter: current_user,
      account: Current.account
    )
    builder.perform
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.info "[Agent#bulk_create] ignoring email #{email}, errors: #{e.record.errors}"
  end

  def clear_onboarding_step
    Current.account.custom_attributes.delete('onboarding_step')
    Current.account.save!
  end

  def available_agent_count
    Current.account.usage_limits[:agents] - Current.account.account_users.count
  end

  def delete_user_record(agent)
    DeleteObjectJob.perform_later(agent) if agent.reload.account_users.blank?
  end
end

Api::V1::Accounts::AgentsController.prepend_mod_with('Api::V1::Accounts::AgentsController')
