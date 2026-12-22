# One independent snapshot per listing and provider. A failed replacement
# keeps the last good dates until a valid replacement arrives or it is removed.
class Agenda::PropertyCalendar < ApplicationRecord
  belongs_to :service, class_name: 'Agenda::Service'
  encrypts :source_url
  self.filter_attributes += [:source_url]
  validates :provider, inclusion: { in: Agenda::PropertySource::PROVIDERS }, uniqueness: { scope: :service_id }
  validate :stay_only

  def details(local)
    today = service.calendar.zone.today.iso8601
    ranges = nights.select { |_, last| last >= today }
    inventory = Agenda::ImportedNights.new(service, ranges)
    conflicts = local.select { |event| inventory.overlaps?(event) }.map { |event| event.quote.values_at('arrival', 'departure') }
    slice(:provider, :last_success_at, :sample).merge(configured: persisted?, syncing: refreshing?, failure: status_error,
                                                      ranges: ranges, conflicts: conflicts)
  end

  def refreshing?
    refresh_id.present? && requested_at > 5.minutes.ago
  end

  def request_refresh!
    return if refreshing?

    update!(refresh_id: SecureRandom.uuid, requested_at: Time.current, started_at: nil)
    Agenda::PropertyImportJob.perform_later(id, refresh_id)
  end

  private

  def status_error
    refresh_id.present? && !refreshing? ? 'fetch' : failure
  end

  def stay_only
    errors.add(:service, :invalid) unless service&.stay?
  end
end
