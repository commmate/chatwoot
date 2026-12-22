require 'rails_helper'

RSpec.describe Agenda::PropertySource do
  let(:url) { 'https://www.airbnb.com/calendar/ical/123.ics?s=sample' }
  let(:booking) { 'https://ical.booking.com/v1/export?t=sample' }

  it 'only accepts known HTTPS endpoints for the selected provider' do
    expect(described_class.valid?('booking', booking)).to be(true)
    expect(described_class.valid?('airbnb', url)).to be(true)
    [booking, 'file:///etc/hosts', 'http://localhost', 'https://127.0.0.1', url.sub('.com', '.com.bad.test'), url.sub('www', 'name@www'),
     url.sub('https', 'http'), url.sub('.com', '.com:8080'), url.sub('123', '..'), "#{url}#no", nil].each do |bad|
      expect(described_class.valid?('airbnb', bad)).to be(false)
    end
  end

  it 'enforces SSRF protection even when private webhook delivery is allowed' do
    allow(SsrfFilter::DEFAULT_RESOLVER).to receive(:call).and_return([IPAddr.new('127.0.0.1')])
    expect(Net::HTTP).not_to receive(:start)
    with_modified_env SAFE_FETCH_ALLOW_PRIVATE_NETWORK: 'true' do
      expect { described_class.fetch('airbnb', url) }.to raise_error(SsrfFilter::PrivateIPAddress)
    end
  end

  it 'reads only the complete bytes from a recognized export' do
    allow(SsrfFilter::DEFAULT_RESOLVER).to receive(:call).and_return([IPAddr.new('8.8.8.8')])
    file = Rails.root.join('spec/fixtures/agenda/booking.ics').binread
    stub_request(:get, booking).to_return(status: 200, body: file)
    expect(described_class.fetch('booking', booking)).to eq(file)
  end

  it 'rejects redirects, partial responses and oversized streams' do
    allow(SsrfFilter::DEFAULT_RESOLVER).to receive(:call).and_return([IPAddr.new('8.8.8.8')])
    stub_request(:get, url).to_return(status: 302, headers: { 'Location' => booking })
    expect { described_class.fetch('airbnb', url) }.to raise_error(SafeFetch::HttpError)
    expect(a_request(:get, booking)).not_to have_been_made
    stub_request(:get, url).to_return(status: 206)
    expect { described_class.fetch('airbnb', url) }.to raise_error(SafeFetch::HttpError)
    stub_request(:get, url).to_return(status: 200, body: 'X' * 600_000)
    expect { described_class.fetch('airbnb', url) }.to raise_error(SafeFetch::FileTooLargeError)
  end
end
