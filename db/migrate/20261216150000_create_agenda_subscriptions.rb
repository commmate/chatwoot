class CreateAgendaSubscriptions < ActiveRecord::Migration[8.0]
  def change
    create_table :agenda_subscriptions do |t|
      t.references :account_user, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :feed_nonce
      t.text :google_refresh_token
      t.string :google_calendar
      t.jsonb :google_events, null: false, default: {}
      t.datetime :google_synced_at
      t.boolean :google_error, null: false, default: false
      t.timestamps
    end
    add_index :agenda_subscriptions, :feed_nonce, unique: true
  end
end
