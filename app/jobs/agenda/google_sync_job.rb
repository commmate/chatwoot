class Agenda::GoogleSyncJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(id = nil)
    return unless Agenda::GoogleCalendar.configured?
    return enqueue_connected unless id

    record = Agenda::Subscription.find_by(id: id)
    return unless record

    record.with_lock do
      next unless record.google_calendar? && Agenda::Subscription.allowed?(record.account_user)

      Agenda::GoogleCalendar.new(record).sync!
    rescue Agenda::GoogleCalendar::ConnectionError
      record.update!(google_error: true)
    end
  end

  private

  def enqueue_connected
    Agenda::Subscription.where.not(google_calendar: nil).find_each do |record|
      self.class.perform_later(record.id) if Agenda::Subscription.allowed?(record.account_user)
    end
  end
end
