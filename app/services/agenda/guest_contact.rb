class Agenda::GuestContact
  def initialize(account, attributes)
    @contacts = account.contacts
    @name = attributes[:guest_name].to_s.strip
    @email = attributes[:guest_email].to_s.strip.downcase.presence
    phone = attributes[:guest_phone].to_s.strip.presence
    raise ArgumentError if @name.blank? || @name.length > 120 || phone.present? == @email.present?

    @phone = canonical_phone(phone) if phone
  end

  # Public confirmations are serialized by the account calendar lock. The
  # appointment and any contact changes commit or roll back together.
  def attributes
    { guest_name: @name, guest_phone: @phone, guest_email: @email, contact: resolve }
  end

  private

  def canonical_phone(phone)
    number = phone.gsub(/[\s().-]/, '')
    raise ArgumentError unless number.match?(/\A\+[1-9]\d{5,14}\z/)

    parsed = TelephoneNumber.parse(number)
    raise ArgumentError unless parsed.valid?

    parsed.e164_number
  end

  def resolve
    scope = @phone ? @contacts.where(phone_number: @phone) : @contacts.where('LOWER(email) = ?', @email)
    matches = scope.lock.limit(2).to_a
    return if matches.many?
    return @contacts.create!(name: @name, phone_number: @phone, email: @email) if matches.empty?

    contact = matches.first
    contact.update!(name: @name) if contact.name.blank?
    contact
  end
end
