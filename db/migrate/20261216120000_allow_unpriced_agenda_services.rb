class AllowUnpricedAgendaServices < ActiveRecord::Migration[8.0]
  def change
    change_column_null :agenda_services, :price_cents, true, 0
  end
end
