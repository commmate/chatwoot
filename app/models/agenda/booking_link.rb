class Agenda::BookingLink < ApplicationRecord
  RESERVED = %w[admin agenda api app auth book booking dashboard edit help login new public quote settings signup slots support].freeze
  UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  belongs_to :calendar, class_name: 'Agenda::Calendar'
  normalizes :slug, with: ->(value) { value.parameterize }
  validates :slug, uniqueness: true, length: { in: 3..64 }, exclusion: { in: RESERVED }
  validates :slug, format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validates :slug, format: { without: UUID }

  def self.suggest(account)
    base = account.name.parameterize.first(48).delete_suffix('-')
    base = 'studio' if base.length < 3
    candidate = base
    suffix = 1
    while RESERVED.include?(candidate) || candidate.match?(UUID) || exists?(slug: candidate)
      suffix += 1
      candidate = "#{base}-#{suffix}"
    end
    candidate
  end

  # Retain previous links as aliases. Never transfer an old URL to another business.
  def self.select!(calendar, slug)
    link = calendar.booking_links.find_or_initialize_by(slug: slug)
    return if link.persisted? && link.current?

    calendar.booking_links.find_by(current: true)&.update!(current: false)
    link.update!(current: true)
  end
end
