class AddGuestCapacityToAgendaServices < ActiveRecord::Migration[8.0]
  def change
    add_column :agenda_services, :max_guests, :integer
    add_check_constraint :agenda_services, 'max_guests IS NULL OR (stay AND max_guests > 0)', name: 'agenda_stay_capacity'
  end
end
