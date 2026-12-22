class CreateAgendaPropertyCalendars < ActiveRecord::Migration[8.0]
  def change
    create_table :agenda_property_calendars do |t|
      t.references :service, null: false, index: false, foreign_key: { to_table: :agenda_services, on_delete: :cascade }
      t.string :provider, null: false
      t.text :source_url
      t.boolean :sample, null: false, default: false
      t.jsonb :nights, null: false, default: []
      t.datetime :last_success_at
      t.datetime :requested_at
      t.datetime :started_at
      t.string :refresh_id
      t.string :failure
      t.timestamps
    end
    add_index :agenda_property_calendars, [:service_id, :provider], unique: true
  end
end
