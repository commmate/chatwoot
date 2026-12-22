class Agenda::Quote
  attr_reader :services, :coupon, :stay

  def initialize(calendar, attributes, include_hidden: false)
    @calendar = calendar
    @services = selected_services(attributes[:service_ids], include_hidden)
    @stay = selected_stay(attributes) if services.any?(&:stay?)
    @rate = Agenda::StayRate.new(stay.service, attributes) if stay
    @subtotal = calculate_subtotal
    # The browser must be able to represent the full subtotal and percentage product exactly.
    raise ArgumentError if @subtotal > 90_071_992_547_409

    @coupon = available_coupon(attributes[:coupon]) if attributes[:coupon].present?
  end

  def duration
    services.sum(&:duration) unless stay
  end

  def details
    # Integer cents, rounded half up once on the full subtotal.
    discount = coupon ? ((@subtotal * coupon.percentage) + 50) / 100 : 0
    { items: services.map(&:details), currency: @calendar.currency, duration: duration, coupon: coupon&.code, percentage: coupon&.percentage,
      subtotal_cents: @subtotal, discount_cents: discount, total_cents: @subtotal - discount }.merge(stay ? stay.details.merge(@rate.details) : {})
  end

  def verify!(attributes)
    expected = details.slice(:duration, :subtotal_cents, :total_cents, :currency)
    expected.merge!(stay.details, rate_version: stay.service.rate_version) if stay
    raise CustomExceptions::Agenda::Unavailable unless expected.all? { |key, value| attributes[key].to_s == value.to_s }
  end

  private

  def calculate_subtotal
    return @rate.nightly_cents.to_i * stay.nights if stay

    services.sum { |service| service.price_cents.to_i }
  end

  def selected_stay(attributes)
    raise ArgumentError unless services.one?

    Agenda::Stay.new(@calendar, services.first).select!(attributes)
  end

  def selected_services(selection, include_hidden)
    raise ArgumentError unless selection.is_a?(Array) && selection.size.between?(1, 20)

    ids = selection.map { |id| Integer(id.to_s, 10) }
    raise ArgumentError unless ids.uniq == ids

    catalog = include_hidden ? @calendar.bookable_services : @calendar.public_services
    catalog.find(ids)
  end

  def available_coupon(code)
    coupon = @calendar.coupons.find_by(code: code, active: true)
    raise CustomExceptions::Agenda::InvalidCoupon unless coupon && coupon.uses < coupon.usage_limit && @subtotal.positive?

    coupon
  end
end
