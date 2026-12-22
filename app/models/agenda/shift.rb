class Agenda::Shift < ApplicationRecord
  belongs_to :account_user

  validates :weekday, numericality: { only_integer: true, in: 0..6 }
  validates :opens_at, :closes_at, format: { with: /\A(?:[01]\d|2[0-3]):[0-5]\d\z/ }
  validates :closes_at, comparison: { greater_than: :opens_at }
  validates :opens_at, uniqueness: { scope: [:account_user_id, :weekday] }
  validate :no_overlap

  private

  def no_overlap
    others = self.class.where(account_user_id: account_user_id, weekday: weekday).where.not(id: id)
    errors.add(:opens_at, :invalid) if others.exists?(['opens_at <= ? AND closes_at >= ?', closes_at, opens_at])
  end
end
