class Agenda::Assignment < ApplicationRecord
  belongs_to :service, class_name: 'Agenda::Service'
  belongs_to :account_user

  validates :account_user_id, uniqueness: { scope: :service_id }
end
