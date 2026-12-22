class Agenda::Coupon < ApplicationRecord
  belongs_to :calendar, class_name: 'Agenda::Calendar'

  normalizes :code, with: ->(value) { value.strip.upcase }
  validates :code, format: { with: /\A[A-Z0-9_-]{3,32}\z/ }, uniqueness: { scope: :calendar_id }
  validates :percentage, numericality: { only_integer: true, in: 1..100 }
  validates :usage_limit, numericality: { only_integer: true, in: 1..2_147_483_647, greater_than_or_equal_to: :uses }

  def redeem!
    update!(uses: uses + 1)
  end

  def details
    slice(:id, :code, :active, :percentage, :usage_limit, :uses)
  end
end
