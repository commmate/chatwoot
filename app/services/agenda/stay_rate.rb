# A rate covers the entire property for one local night. Rates are stored
# as integer minor units, indexed by party size starting at one guest.
class Agenda::StayRate
  attr_reader :guest_count, :nightly_cents

  def initialize(service, attributes)
    raise CustomExceptions::Agenda::Unavailable if attributes.key?(:rate_version) && attributes[:rate_version] != service.rate_version

    count = attributes[:guest_count].to_s
    raise ArgumentError unless count.match?(/\A[1-9]\d{0,9}\z/) && count.to_i <= service.max_guests.to_i

    @service = service
    @guest_count = count.to_i
    @nightly_cents = calculate
  end

  def details
    { guest_count: guest_count, nightly_cents: nightly_cents, rate_version: @service.rate_version }
  end

  private

  def calculate
    case @service.pricing_mode
    when 'flat'
      @service.price_cents
    when 'tiered'
      @service.guest_rates.fetch(guest_count - 1)
    when 'extra'
      @service.price_cents + ([guest_count - @service.included_guests, 0].max * @service.extra_guest_cents)
    end
  end
end
