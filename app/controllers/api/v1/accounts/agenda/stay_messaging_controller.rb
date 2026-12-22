class Api::V1::Accounts::Agenda::StayMessagingController < Api::V1::Accounts::Agenda::BaseController
  before_action :require_messaging

  def show
    choices = inboxes.includes(:channel).map { |item| item.slice(:id, :name).merge(templates: ::Agenda::StayMessaging.templates(item)) }
    config = calendar.stay_messaging
    visible = choices.any? { |item| item['id'] == config['inbox_id'] }
    render json: { inboxes: choices, labels: labels.order(:title).select(:id, :title), settings: visible ? config : {},
                   restricted: config.present? && !visible }
  end

  def update
    settings = params[:enabled] == false ? {} : validated_settings
    ::Agenda::Calendar.write(Current.account) { |record| record.update!(stay_messaging: settings) }
    head :no_content
  end

  private

  def validated_settings
    inbox = inboxes.find(params.require(:inbox_id))
    label = labels.find(params.require(:label_id))
    keys = ::Agenda::StayMessaging.templates(inbox).pluck(:key)
    choices = params.permit(:receipt, :confirmation).to_h.compact_blank
    raise ArgumentError unless choices.values.uniq.size == choices.size && (choices.values - keys).empty?

    choices.merge(inbox_id: inbox.id, label_id: label.id)
  end

  def inboxes
    Current.user.assigned_inboxes.where(account_id: Current.account.id, channel_type: 'Channel::Whatsapp')
  end

  def labels
    Current.account.labels.campaign_labels
  end
end
