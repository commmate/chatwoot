# Keep the bearer URL in the outbound provider body only. Delegate all
# persistence, status and webhook operations to the original safe message.
class Agenda::WhatsappMessage < SimpleDelegator
  attr_reader :outgoing_content

  def initialize(message, content)
    super(message)
    @outgoing_content = content
  end
end
