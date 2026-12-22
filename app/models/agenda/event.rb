class Agenda::Event < ApplicationRecord
  belongs_to :calendar, class_name: 'Agenda::Calendar'
  belongs_to :account_user, optional: true
  belongs_to :stay_service, class_name: 'Agenda::Service', optional: true
  belongs_to :original_event, class_name: 'Agenda::Event', optional: true
  has_one :change_request, class_name: 'Agenda::Event', foreign_key: :original_event_id, inverse_of: :original_event, dependent: :delete
  has_many :stay_notices, class_name: 'Agenda::StayNotice', dependent: :nullify
  belongs_to :reserved_by, class_name: 'AccountUser', optional: true
  validates :account_user, presence: true, unless: :stay_service_id?
  validates :stay_service, presence: true, if: -> { kind == 'block' || stay_request? }
  belongs_to :contact, optional: true
  belongs_to :conversation, optional: true
  belongs_to :linked_by, class_name: 'AccountUser', optional: true
  has_many :deliveries, class_name: 'Agenda::Delivery', dependent: :delete_all

  validates :title, presence: true, length: { maximum: 1700 }
  validates :kind, inclusion: { in: %w[event meeting appointment block stay_request] }
  validates :contact, presence: true, if: -> { kind == 'meeting' }
  validates :location, presence: true, if: -> { kind == 'meeting' }
  validates :ends_at, comparison: { greater_than: :starts_at }
  validates :guest_name, length: { maximum: 120 }
  validates :guest_email, length: { maximum: 254 }, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :guest_phone, format: { with: /\A\+[1-9]\d{5,14}\z/ }, allow_blank: true

  scope :overlapping, ->(from, to) { where('starts_at < ? AND ends_at > ?', to, from) }

  # Only the public confirmation path issues a request ID, independent of later contact linking.
  attr_readonly :request_id

  # A staff booking may also be linked to a conversation in the creation transaction.
  after_create_commit :enqueue_booking_created, if: -> { kind == 'appointment' }
  after_update_commit { enqueue_booking_created if saved_change_to_confirmed_at? && confirmed_at.present? }

  after_update_commit :enqueue_verified_confirmation, if: -> { saved_change_to_linked_at?(from: nil) && request_id? && kind == 'appointment' }

  def stay_request?
    kind == 'stay_request'
  end

  def booked_at
    confirmed_at || created_at
  end

  def booking_origin
    request_id.present? ? 'public' : 'staff'
  end

  def details
    data = slice(:id, :quote, :kind, :title, :location, :starts_at, :ends_at, :account_user_id, :guest_name, :guest_email,
                 :guest_phone, :completed_at, :review_sent_at)
           .merge(contact_name: contact&.name, linked: conversation_id.present?, deliveries: deliveries.map(&:details))
    return data unless stay_service_id && request_id

    data[:previous_dates] = original_event.quote.slice('arrival', 'departure') if original_event_id
    data.merge(notices: stay_notices.map(&:details))
  end

  private

  def enqueue_verified_confirmation
    calendar.account.automation_rules.active.where(event_name: Agenda::RuleValidator::CREATED).find_each do |rule|
      automation = Agenda::Automation.new(rule)
      next unless automation.confirmation_link?

      due = automation.due_at(self)
      Agenda::DeliveryJob.perform_later(id, rule.id, due) if automation.applicable?(self, due)
    end
  end

  # Dispatch only committed appointments. The minute sweep can recover a missed
  # enqueue using the same timestamp and unique booking/rule receipt.
  def enqueue_booking_created
    calendar.account.automation_rules.active.where(event_name: Agenda::RuleValidator::CREATED).find_each do |rule|
      Agenda::DeliveryJob.perform_later(id, rule.id, booked_at) if Agenda::Automation.new(rule).applicable?(self, booked_at)
    end
  end
end
