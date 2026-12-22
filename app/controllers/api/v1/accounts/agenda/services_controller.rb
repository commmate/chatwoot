class Api::V1::Accounts::Agenda::ServicesController < Api::V1::Accounts::Agenda::BaseController
  def create
    ::Agenda::Calendar.write(Current.account) { |record| record.services.create!(service_params) }
    head :created
  end

  def update
    ::Agenda::Calendar.write(Current.account) { |record| record.services.find(params[:id]).update!(service_params) }
    head :no_content
  end

  def destroy
    ::Agenda::Calendar.write(Current.account) do |record|
      service = record.services.find(params[:id])
      raise Pundit::NotAuthorizedError if service.assignments.exists? && !permitted?('settings_agents_manage')

      if service.stay? && record.events.where(stay_service: service).exists?(['ends_at > ?', Time.current])
        return render json: { error: 'occupied' }, status: :conflict
      end

      service.destroy!
    end
    head :no_content
  end

  private

  def service_params
    # Assignments are managed exclusively through the account's agent settings.
    raise Pundit::NotAuthorizedError if params.key?(:provider_ids) || params.key?(:account_user_ids)

    attributes = params.permit(:name, :duration, :price_cents, :stay, :check_in, :check_out, :active, :max_guests,
                               :pricing_mode, :included_guests, :extra_guest_cents, guest_rates: [])
    %i[max_guests pricing_mode price_cents included_guests extra_guest_cents guest_rates].each do |key|
      raise ArgumentError if params.key?(key) && !attributes.key?(key)
    end

    attributes
  end
end
