class Agenda::Service < ApplicationRecord
  belongs_to :calendar, class_name: 'Agenda::Calendar'
  has_many :assignments, class_name: 'Agenda::Assignment', dependent: :delete_all
  has_many :account_users, through: :assignments

  before_validation :default_included_guests, if: :will_save_change_to_pricing_mode?
  normalizes :name, with: ->(value) { value.strip }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { scope: :calendar_id }
  validates :price_cents, numericality: { only_integer: true, in: 0..2_147_483_647 }, allow_nil: true
  validates :duration, numericality: { only_integer: true, in: 1..1440 }, unless: :stay?
  validates :check_in, :check_out, format: { with: /\A(?:[01]\d|2[0-3]):[0-5]\d\z/ }, if: :stay?
  validates :duration, absence: true, if: :stay?
  validates :max_guests, numericality: { only_integer: true, in: 1..2_147_483_647 }, allow_nil: true, if: :stay?
  validates :check_in, :check_out, :max_guests, absence: true, unless: :stay?
  validates :max_guests, presence: true, if: -> { stay? && active? }
  validates :pricing_mode, inclusion: { in: %w[flat tiered extra] }
  validates :included_guests, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: ->(record) { record.max_guests.to_i } },
                              if: -> { pricing_mode == 'extra' }
  validates :extra_guest_cents, numericality: { only_integer: true, in: 0..2_147_483_647 }, if: -> { pricing_mode == 'extra' }
  validates :price_cents, presence: true, if: -> { pricing_mode == 'extra' }
  validates :pricing_mode, inclusion: { in: ['flat'] }, unless: :stay?
  validates :included_guests, :extra_guest_cents, absence: true, unless: -> { pricing_mode == 'extra' }
  validates :price_cents, absence: true, if: -> { pricing_mode == 'tiered' }
  validate :complete_rates
  validates :stay, :active, inclusion: { in: [true, false] }
  validate :immutable_type, on: :update
  scope :appointments, -> { where(stay: false) }

  def details
    fields = slice(:id, :name, :duration, :price_cents)
    return fields unless stay?

    fields.merge(stay_fields, rate_version: rate_version)
  end

  def rate_version
    Digest::SHA256.hexdigest([id, price_cents, stay_fields].to_json)
  end

  private

  def default_included_guests
    self.included_guests = 1 if pricing_mode == 'extra' && included_guests_before_type_cast.nil?
  end

  def stay_fields
    slice(:stay, :check_in, :check_out, :max_guests, :pricing_mode, :included_guests, :extra_guest_cents, :guest_rates)
  end

  def complete_rates
    expected = pricing_mode == 'tiered' ? max_guests : 0
    valid = guest_rates.is_a?(Array) && guest_rates.size == expected &&
            guest_rates.all? { |rate| rate.is_a?(Integer) && rate.between?(0, 2_147_483_647) }
    errors.add(:guest_rates, :invalid) unless valid
  end

  def immutable_type
    errors.add(:stay, :invalid) if will_save_change_to_stay?
  end
end
