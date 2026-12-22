class AddAgendaStayRequests < ActiveRecord::Migration[8.0]
  def change
    add_column :agenda_calendars, :stay_messaging, :jsonb, null: false, default: {}
    change_table :agenda_events, bulk: true do |t|
      t.references :original_event, foreign_key: { to_table: :agenda_events, on_delete: :cascade }, index: { unique: true }
      t.datetime :confirmed_at
      t.datetime :whatsapp_consent_at
      t.string :stay_recipient_digest
    end
    create_table :agenda_stay_notices do |t|
      t.references :calendar, null: false, foreign_key: { to_table: :agenda_calendars, on_delete: :cascade }
      t.references :event, foreign_key: { to_table: :agenda_events, on_delete: :nullify }
      t.references :message, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.uuid :request_id, null: false
      t.string :stage, null: false
      t.string :skip_reason
      t.datetime :claimed_at
      t.string :payload_digest
      t.timestamps
      t.index [:calendar_id, :request_id, :stage], unique: true
    end
  end
end
