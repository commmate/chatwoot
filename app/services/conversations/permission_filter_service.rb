# CommMate: Updated permission filter service to support per-user conversation permissions.
#
# Permission model (permissions stack):
# - Basic Agent: Only sees conversations assigned to them
# - + conversation_participating_manage: Also sees conversations where they participate
# - + conversation_unassigned_manage: Also sees unassigned conversations
# - conversation_manage: Sees all conversations (within accessible inboxes)
# - Administrator: Sees all conversations
#
# Important: This is the source of truth for server-side filtering. Frontend should not re-filter.
#
class Conversations::PermissionFilterService
  attr_reader :conversations, :user, :account

  def initialize(conversations, user, account, plan_hint_selective_filter: false)
    @conversations = conversations
    @user = user
    @account = account
    @plan_hint_selective_filter = plan_hint_selective_filter
  end

  def perform
    return conversations if administrator?

    # Always restrict to inboxes the agent can access.
    base = accessible_conversations

    # Full access within accessible inboxes.
    return base if permission?('conversation_manage')

    # Basic: assigned to me
    visible = base.where(assignee_id: user.id)

    # + Unassigned
    # CommMate treats conversations assigned only to a bot as unassigned to agents.
    visible = visible.or(base.where(assignee_id: nil)) if permission?('conversation_unassigned_manage')

    # + Participating (participant, not necessarily assignee)
    if permission?('conversation_participating_manage')
      participating_ids = ConversationParticipant.where(user_id: user.id).select(:conversation_id)
      visible = visible.or(base.where(id: participating_ids))
    end

    visible
  end

  private

  # Keep this method name for compatibility with Enterprise prepend modules.
  def accessible_conversations
    return hinted_accessible_conversations if @plan_hint_selective_filter

    @accessible_conversations ||= conversations.where(inbox_id: accessible_inbox_ids)
  end

  def accessible_inbox_ids
    user.inboxes.where(account_id: account.id).select(:id)
  end

  # Same rows as accessible_conversations. `inbox_id + 0` keeps the planner from
  # driving the query through an inbox scan, which it grossly misestimates when a
  # highly selective filter (e.g. labels) is present on large accounts (CW-7787).
  def hinted_accessible_conversations
    conversations.where(
      '(conversations.inbox_id + 0) IN (
        SELECT inbox_members.inbox_id FROM inbox_members
        INNER JOIN inboxes ON inboxes.id = inbox_members.inbox_id
        WHERE inbox_members.user_id = :user_id AND inboxes.account_id = :account_id
      )',
      user_id: user.id, account_id: account.id
    )
  end

  def account_user
    @account_user ||= AccountUser.find_by(account_id: account.id, user_id: user.id)
  end

  def user_role
    account_user&.role
  end

  def administrator?
    account_user&.administrator?
  end

  def permissions
    @permissions ||= account_user&.permissions || []
  end

  def permission?(permission)
    permissions.include?(permission)
  end
end

Conversations::PermissionFilterService.prepend_mod_with('Conversations::PermissionFilterService')
