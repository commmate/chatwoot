class CreateCommmateAgenda < ActiveRecord::Migration[8.0]
  def change
    create_calendars
    create_services
    create_coupons
    create_assignments
    create_shifts
    create_events
  end

  private

  def create_calendars
    create_table :agenda_calendars do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.uuid :public_id, null: false, default: -> { 'gen_random_uuid()' }, index: { unique: true }
      t.boolean :published, null: false, default: false
      t.string :time_zone
      t.timestamps
    end
  end

  def create_services
    create_table :agenda_services do |t|
      t.references :calendar, null: false, foreign_key: { to_table: :agenda_calendars, on_delete: :cascade }
      t.string :name, null: false
      t.integer :duration, null: false
      t.integer :price_cents, null: false
      t.check_constraint 'price_cents >= 0', name: 'agenda_nonnegative_price'
      t.index [:calendar_id, :name], unique: true
      t.timestamps
    end
  end

  def create_coupons
    create_table :agenda_coupons do |t|
      t.references :calendar, null: false, foreign_key: { to_table: :agenda_calendars, on_delete: :cascade }
      t.string :code, null: false
      t.integer :percentage, null: false
      t.integer :usage_limit, null: false
      t.integer :uses, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.index [:calendar_id, :code], unique: true
      t.check_constraint 'percentage BETWEEN 1 AND 100 AND uses BETWEEN 0 AND usage_limit AND usage_limit > 0', name: 'agenda_coupon_limits'
      t.timestamps
    end
  end

  def create_assignments
    create_table :agenda_assignments do |t|
      t.timestamps
      t.references :service, null: false, index: false, foreign_key: { to_table: :agenda_services, on_delete: :cascade }
      t.references :account_user, null: false, foreign_key: { on_delete: :cascade }
      t.index [:service_id, :account_user_id], unique: true
    end
  end

  def create_shifts
    create_table :agenda_shifts do |t|
      t.timestamps
      t.references :account_user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.integer :weekday, null: false
      t.string :opens_at, null: false
      t.string :closes_at, null: false
      t.index [:account_user_id, :weekday, :opens_at], unique: true
    end
  end

  def create_events
    create_table :agenda_events do |t|
      t.references :calendar, null: false, index: false, foreign_key: { to_table: :agenda_calendars, on_delete: :cascade }
      t.references :account_user, foreign_key: { on_delete: :nullify }
      t.references :contact, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :title, null: false
      t.string :location
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.jsonb :quote
      t.uuid :request_id
      t.index [:calendar_id, :request_id], unique: true
      t.string :guest_name
      t.string :guest_email
      t.string :guest_phone
      t.index [:calendar_id, :starts_at, :ends_at]
      t.check_constraint 'ends_at > starts_at', name: 'positive_agenda_interval'
      t.timestamps
    end
  end
end
