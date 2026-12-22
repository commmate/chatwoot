class AddAgendaBusinessHours < ActiveRecord::Migration[8.0]
  def change
    # Unset preserves existing provider schedules. An explicit [] is closed all week.
    add_column :agenda_calendars, :business_hours, :jsonb
  end
end
