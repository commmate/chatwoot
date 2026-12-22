# A human must choose the recipient, preview and press Send. No completion callback sends a review.
class Agenda::ReviewMessage
  def initialize(event, member)
    @event = event
    @account = event.calendar.account
    @destination = Agenda::Destination.new(event, member)
    @member = member
  end

  def options
    raise CustomExceptions::Agenda::Unavailable unless available?

    eligible = templates.order(:name).filter_map do |template|
      next if @destination.recipient_issue(template.label_id, Time.current)

      { id: template.id, name: template.name, content: template.text, version: template.lock_version }
    end
    return { templates: [] } if eligible.empty?

    chat = @event.conversation
    { templates: eligible, recipient: chat.contact.name, inbox: chat.inbox.name, number: chat.display_id, revision: @event.updated_at.iso8601(6) }
  end

  # Called with the event locked. A changed conversation or edited template needs a fresh preview.
  def send!(params)
    raise CustomExceptions::Agenda::Unavailable unless available? && params[:revision] == @event.updated_at.iso8601(6)

    template = reviewed_template(params)
    raise Pundit::NotAuthorizedError if @destination.recipient_issue(template.label_id, Time.current)

    message = { content: template.text, private: false, content_attributes: { agenda_review: @event.id } }
    Messages::MessageBuilder.new(@member.user, @event.conversation, message).perform
    @event.update!(review_sent_at: Time.current)
  end

  private

  def reviewed_template(params)
    template = templates.lock.find(params.require(:template_id))
    raise CustomExceptions::Agenda::Unavailable unless params.require(:version).to_s == template.lock_version.to_s

    template
  end

  def available?
    @event.completed_at? && !@event.review_sent_at? && @event.conversation_id?
  end

  def templates
    Agenda::MessageTemplate.where(account: @account, purpose: 'review')
  end
end
