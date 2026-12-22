class CreateAgendaBookingLinks < ActiveRecord::Migration[8.0]
  def change
    create_table :agenda_booking_links do |t|
      t.references :calendar, null: false, foreign_key: { to_table: :agenda_calendars, on_delete: :cascade }
      t.string :slug, null: false, index: { unique: true }
      t.boolean :current, null: false, default: true
      t.index :calendar_id, unique: true, where: 'current', name: 'one_current_agenda_booking_link'
      t.timestamps
    end
  end
end
