require 'rails_helper'

RSpec.describe Agenda::PropertySnapshot do
  let(:sample) { Rails.root.join('spec/fixtures/agenda/airbnb.ics').read }
  let(:event) { sample[/BEGIN:VEVENT.*END:VEVENT/m] }

  it 'parses unfolded calendar dates and ignores names and exact duplicates' do
    twin = sample.sub(event, [event, event].join("\n")).gsub('20270206', "2027\n 0206")
    expect(described_class.parse(twin)).to eq([%w[2027-02-03 2027-02-06]])
  end

  it 'skips cancellations and transparent events' do
    ['STATUS:CANCELLED', 'TRANSP:TRANSPARENT'].each do |field|
      expect(described_class.parse(sample.sub('SUMMARY:', "#{field}\nSUMMARY:"))).to be_empty
    end
    expect(described_class.parse(sample.sub(event, ''))).to be_empty
  end

  it 'rejects ambiguous revisions, unsupported events and incomplete snapshots as a whole' do
    invalid = [sample.sub(event, "#{event}\n#{event.sub('20270203', '20270204')}"), sample.sub('20270206', '20270203'),
               sample.sub('20270206', '20270230'), sample.sub('20270206', '20270206T010000Z'), sample.sub('DTSTART', 'X-DTSTART'),
               sample.sub('END:VCALENDAR', ''), sample.sub('SUMMARY:', "RRULE:FREQ=DAILY\nSUMMARY:"), 'not a calendar', '', 'X' * 600_000]
    invalid.each { |body| expect { described_class.parse(body) }.to raise_error(ArgumentError) }
  end
end
