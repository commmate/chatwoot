class AddAgendaStays < ActiveRecord::Migration[8.0]
  def change
    change_table :agenda_services, bulk: true do |t|
      t.boolean :stay, default: false, null: false
      t.string :check_in
      t.string :check_out
    end
    change_column_null :agenda_services, :duration, true
    add_check_constraint :agenda_services, <<~SQL.squish, name: 'agenda_service_schedule'
      (stay AND check_in IS NOT NULL AND check_out IS NOT NULL AND duration IS NULL) OR
      (NOT stay AND check_in IS NULL AND check_out IS NULL AND duration IS NOT NULL)
    SQL
    # One listing is one inventory unit. Staff attribution never consumes a provider slot.
    add_reference :agenda_events, :stay_service, foreign_key: { to_table: :agenda_services, on_delete: :nullify }, index: false
    add_reference :agenda_events, :reserved_by, foreign_key: { to_table: :account_users, on_delete: :nullify }
    add_index :agenda_events, [:stay_service_id, :starts_at, :ends_at], where: 'stay_service_id IS NOT NULL'
    add_check_constraint :agenda_events, 'stay_service_id IS NULL OR account_user_id IS NULL', name: 'agenda_stay_inventory'
  end
end
