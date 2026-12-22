class AddAgendaMessageTemplates < ActiveRecord::Migration[8.0]
  def change
    create_table :agenda_message_templates do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :purpose, null: false
      t.text :body, null: false
      t.text :review_url
      t.references :label, foreign_key: { on_delete: :nullify }
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :agenda_message_templates, 'account_id, lower(name)', unique: true, name: 'unique_agenda_template_name'
    add_column :agenda_events, :completed_at, :datetime
    add_column :agenda_events, :review_sent_at, :datetime
  end
end
