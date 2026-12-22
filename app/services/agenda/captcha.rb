class Agenda::Captcha
  attr_reader :site_key

  def initialize
    @site_key = GlobalConfigService.load('HCAPTCHA_SITE_KEY', '')
    @server_configured = GlobalConfigService.load('HCAPTCHA_SERVER_KEY', '').present?
  end

  def configured?
    site_key.present? && @server_configured
  end

  def unavailable?
    !configured? && (Rails.env.production? || site_key.present? || @server_configured)
  end

  def verify(response)
    return :unavailable if unavailable?
    return :verified unless configured?
    return :invalid if response.blank?

    ChatwootCaptcha.new(response).valid? == true ? :verified : :invalid
  rescue HTTParty::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, JSON::ParserError, TypeError
    :unavailable
  end
end
