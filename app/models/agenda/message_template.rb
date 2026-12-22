class Agenda::MessageTemplate < ApplicationRecord
  belongs_to :account
  belongs_to :label, optional: true

  normalizes :name, :body, :review_url, with: ->(value) { value.strip.presence }
  validates :name, presence: true, length: { maximum: 100 }, uniqueness: { case_sensitive: false, scope: :account_id }
  validates :body, presence: true, length: { maximum: 1500 }
  validates :purpose, inclusion: { in: %w[confirmation review] }
  validate :validate_content

  def text
    link = purpose == 'confirmation' ? Agenda::ManagementLink::PLACEHOLDER : review_url
    "#{body}\n#{link}"
  end

  def details
    slice(:id, :name, :body, :purpose, :review_url, :label_id, :lock_version)
  end

  private

  def validate_content
    errors.add(:body, :invalid) if body.to_s.include?('[[') || body.to_s.match?(%r{/manage#}i)
    errors.add(:purpose, :invalid) if purpose == 'confirmation' && (review_url || label_id)
    validate_review if purpose == 'review'
  end

  def validate_review
    errors.add(:label_id, :invalid) unless account.labels.campaign_labels.exists?(id: label_id)
    errors.add(:review_url, :invalid) unless valid_review_url?
  end

  def valid_review_url?
    return false if review_url.blank? || review_url.length > 2048 || review_url.match?(%r{\s|/manage#|\[\[}i)

    uri = URI.parse(review_url)
    uri.is_a?(URI::HTTPS) && uri.host.present? && !uri.userinfo
  rescue URI::InvalidURIError
    false
  end
end
