class AddManagementToAgendaDeliveries < ActiveRecord::Migration[8.0]
  def change
    add_column :agenda_deliveries, :management_nonce, :string
    add_column :agenda_deliveries, :recipient_digest, :string
    add_index :agenda_deliveries, :management_nonce, unique: true, where: 'management_nonce IS NOT NULL'
  end
end
