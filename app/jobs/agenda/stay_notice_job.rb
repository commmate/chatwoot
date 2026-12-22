class Agenda::StayNoticeJob < ApplicationJob
  queue_as :medium

  def perform(id)
    Agenda::StayNotice.transaction { Agenda::StayNotice.lock.find_by(id: id)&.prepare! }
  ensure
    Current.reset
  end
end
