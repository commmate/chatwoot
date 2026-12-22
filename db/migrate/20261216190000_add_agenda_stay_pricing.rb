class AddAgendaStayPricing < ActiveRecord::Migration[8.0]
  def change
    change_table :agenda_services, bulk: true do |t|
      t.string :pricing_mode, null: false, default: 'flat'
      t.integer :included_guests
      t.integer :extra_guest_cents
      t.jsonb :guest_rates, null: false, default: []
    end
  end
end
