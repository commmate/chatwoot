class AddAgendaServiceVisibility < ActiveRecord::Migration[8.0]
  def change
    add_column :agenda_services, :active, :boolean, default: true, null: false
  end
end
