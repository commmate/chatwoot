module Agenda
  def self.available?(account)
    account&.active? && account.feature_enabled?('commmate_agenda')
  end

  def self.templates?(account)
    account&.active? && account.feature_enabled?('commmate_booking_messages')
  end

  def self.messaging?(account)
    available?(account) && templates?(account)
  end

  def self.enabled?(member)
    member.administrator? || member.permissions.include?('agenda_manage')
  end

  def self.permitted_members(account)
    members = account.account_users
    members.administrator.or(members.where("'agenda_manage' = ANY(access_permissions)"))
  end

  def self.table_name_prefix
    'agenda_'
  end
end
