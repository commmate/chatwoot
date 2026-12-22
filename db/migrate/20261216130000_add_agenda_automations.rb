class AddAgendaAutomations < ActiveRecord::Migration[8.0]
  def change
    change_table :agenda_events, bulk: true do |t|
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.references :linked_by, foreign_key: { to_table: :account_users, on_delete: :nullify }
      t.string :destination_digest
      t.datetime :linked_at
      t.index [:calendar_id, :ends_at]
    end

    create_table :agenda_deliveries do |t|
      t.references :event, null: false, index: false, foreign_key: { to_table: :agenda_events, on_delete: :cascade }
      t.references :automation_rule, null: false, foreign_key: { on_delete: :cascade }
      t.references :message, foreign_key: { on_delete: :nullify }
      t.datetime :due_at, null: false
      t.string :skip_reason
      t.index [:event_id, :automation_rule_id], unique: true
      t.timestamps
    end
  end
end
