class Agenda::Calendar < ApplicationRecord
  belongs_to :account
  has_many :booking_links, class_name: 'Agenda::BookingLink', dependent: :delete_all
  has_many :services, class_name: 'Agenda::Service', dependent: :delete_all
  has_many :coupons, class_name: 'Agenda::Coupon', dependent: :delete_all
  has_many :events, class_name: 'Agenda::Event', dependent: :delete_all

  validates :account_id, uniqueness: true
  validates :time_zone, inclusion: { in: TZInfo::Timezone.all_identifiers }, allow_nil: true

  def bookable_services
    assigned = Agenda::Assignment.where(account_user_id: Agenda.permitted_members(account).select(:id)).select(:service_id)
    services.where(stay: true).where.not(max_guests: nil).or(services.appointments.where(id: assigned))
  end

  def public_services
    bookable_services.where(active: true)
  end

  def zone
    ActiveSupport::TimeZone[time_zone || account.reporting_timezone.presence || 'UTC']
  end

  def currency
    account.custom_attributes&.dig('billing_currency').to_s.upcase == 'USD' ? 'USD' : 'BRL'
  end

  def details
    { currency: currency, time_zone: zone.tzinfo.name, today: zone.today.iso8601 }
  end

  def self.for_account(account)
    find_or_initialize_by(account: account)
  end

  # All event, schedule and catalogue changes serialize on one row per account.
  def self.write(account)
    calendar = find_by(account: account) || account.with_lock { find_or_create_by!(account: account) }
    calendar.with_lock { yield(calendar) }
  end
end
