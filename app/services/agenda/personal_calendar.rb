class Agenda::PersonalCalendar
  def initialize(member)
    @member = member
  end

  def appointments
    raise ActiveRecord::RecordNotFound unless Agenda::Subscription.allowed?(@member)

    Agenda::Event.joins(:calendar).where(account_user_id: @member.id, kind: 'appointment',
                                         agenda_calendars: { account_id: @member.account_id }).select(:id, :starts_at, :ends_at, :updated_at)
  end

  def uid(event)
    key = Rails.application.key_generator.generate_key('agenda-calendar-uid')
    OpenSSL::HMAC.hexdigest('SHA256', key, "#{@member.id}/#{event.id}").first(48)
  end

  def title
    @member.account.locale.to_s.start_with?('pt') ? 'Agendamento' : 'Appointment'
  end

  # A complete, read-only snapshot. No free-form fields, invites, addresses or
  # meeting links. Fixed strings and UTC timestamps fit RFC 5545's 75 octets.
  def render
    lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//CommMate//Agenda//EN', 'CALSCALE:GREGORIAN', 'X-WR-CALNAME:Agenda']
    appointments.find_each do |event|
      lines.push('BEGIN:VEVENT', "UID:#{uid(event)}@agenda", "DTSTAMP:#{timestamp(event.updated_at)}",
                 "LAST-MODIFIED:#{timestamp(event.updated_at)}", "DTSTART:#{timestamp(event.starts_at)}", "DTEND:#{timestamp(event.ends_at)}",
                 "SUMMARY:#{title}", 'CLASS:PRIVATE', 'END:VEVENT')
    end
    lines.push('END:VCALENDAR', '').join("\r\n")
  end

  private

  def timestamp(time)
    time.utc.strftime('%Y%m%dT%H%M%SZ')
  end
end
