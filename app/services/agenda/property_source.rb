# Never use the development webhook exemption for private networks here.
class Agenda::PropertySource
  MAX_BYTES = 512.kilobytes
  PROVIDERS = %w[airbnb booking].freeze

  def self.demo?
    Rails.env.development? && ENV['AGENDA_STAY_DEMO'] == 'true'
  end

  def self.valid?(provider, value)
    return false unless value.is_a?(String) && value.bytesize.between?(1, 2048)

    uri = URI.parse(value)
    uri.is_a?(URI::HTTPS) && uri.port == 443 && endpoint?(provider, uri)
  rescue URI::InvalidURIError
    false
  end

  def self.endpoint?(provider, uri)
    return false if uri.userinfo || uri.fragment

    case provider
    when 'airbnb'
      %w[www.airbnb.com airbnb.com].include?(uri.host) && uri.request_uri.match?(%r{\A/calendar/ical/\d+\.ics\?s=[a-zA-Z0-9._~%+=-]+\z})
    when 'booking'
      uri.host == 'ical.booking.com' && uri.request_uri.match?(%r{\A/v1/export\?t=[a-zA-Z0-9._~%+=-]+\z})
    else false
    end
  end

  def self.read(record)
    if record.sample?
      raise ArgumentError unless demo? && PROVIDERS.include?(record.provider)

      return Rails.root.join('spec/fixtures/agenda', "#{record.provider}.ics").binread(MAX_BYTES + 1)
    end

    raise ArgumentError if demo? || !Chatwoot.encryption_configured?

    Timeout.timeout(15) { fetch(record.provider, record.source_url) }
  end

  def self.fetch(provider, url)
    raise ArgumentError unless valid?(provider, url)

    body = +''.b
    SsrfFilter.get(url, max_redirects: 0, headers: { 'Accept-Encoding' => 'identity' },
                        http_options: { open_timeout: 3, read_timeout: 8, max_retries: 0 }) do |response|
      raise SafeFetch::HttpError unless response.code == '200' && response['content-range'].nil?

      raise SafeFetch::FileTooLargeError if response['content-length'].to_i > MAX_BYTES

      response.read_body do |chunk|
        raise SafeFetch::FileTooLargeError if body.bytesize + chunk.bytesize > MAX_BYTES

        body << chunk
      end
    end
    body
  end
end
