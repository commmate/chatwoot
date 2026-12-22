class Agenda::PropertyImportJob < ApplicationJob
  queue_as :scheduled_jobs
  self.enqueue_after_transaction_commit = true

  def perform(id = nil, refresh_id = nil)
    return enqueue_due unless id

    source = claim(id, refresh_id)
    return unless source

    # Fetch outside the booking lock. A replacement, removal or newer refresh
    # invalidates this result before it can change inventory.
    calendar = source.service.calendar
    changes = snapshot(source)
    calendar.with_lock do
      current = Agenda::PropertyCalendar.lock.find_by(id: id, refresh_id: refresh_id)
      current&.update!(changes.merge(refresh_id: nil)) if Agenda.available?(calendar.account.reload)
    end
  end

  private

  def claim(id, refresh_id)
    return unless refresh_id

    Agenda::PropertyCalendar.transaction do
      source = Agenda::PropertyCalendar.lock.find_by(id: id, refresh_id: refresh_id, started_at: nil)
      next unless Agenda.available?(source&.service&.calendar&.account)

      source.update!(started_at: Time.current)
      source
    end
  end

  def enqueue_due
    hour = Time.current.beginning_of_hour
    Agenda::PropertyCalendar.where(requested_at: ...hour).find_each do |source|
      Agenda::PropertyCalendar.transaction do
        current = Agenda::PropertyCalendar.lock.find_by(id: source.id, requested_at: ...hour)
        current.request_refresh! if Agenda.available?(current&.service&.calendar&.account)
      end
    end
  end

  def snapshot(source)
    body = Agenda::PropertySource.read(source)
    { nights: Agenda::PropertySnapshot.parse(body), last_success_at: Time.current, failure: nil }
  rescue ArgumentError
    { failure: 'invalid' }
  rescue SafeFetch::FileTooLargeError
    { failure: 'large' }
  rescue StandardError
    # Transport exceptions can contain the full private export URL.
    { failure: 'fetch' }
  end
end
