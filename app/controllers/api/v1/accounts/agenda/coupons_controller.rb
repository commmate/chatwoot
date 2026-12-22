class Api::V1::Accounts::Agenda::CouponsController < Api::V1::Accounts::Agenda::BaseController
  def create
    ::Agenda::Calendar.write(Current.account) do |record|
      record.coupons.create!(params.permit(:code, :percentage, :usage_limit, :active))
    end
    head :created
  end

  # Keep codes and redemption history stable. Disable a code to retire it.
  def update
    ::Agenda::Calendar.write(Current.account) do |record|
      record.coupons.find(params[:id]).update!(params.permit(:percentage, :usage_limit, :active))
    end
    head :no_content
  end
end
