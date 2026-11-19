<script setup>
import { ref } from 'vue';
import CampaignCard from 'dashboard/components-next/Campaigns/CampaignCard/CampaignCard.vue';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useCampaignAnalytics } from 'dashboard/composables/useCampaignAnalytics';
import { useConfig } from 'dashboard/composables/useConfig';

defineProps({
  campaigns: { type: Array, required: true },
  isLiveChatType: { type: Boolean, default: false },
  showEdit: { type: Boolean, default: false },
  showDelete: { type: Boolean, default: false },
});

const emit = defineEmits(['edit', 'delete', 'analytics', 'viewDetails']);
const ANALYTICS_CAMPAIGN_STATUSES = ['processing', 'completed'];
const { isEnterprise } = useConfig();
const { canViewAnalytics, showPaywall } = useCampaignAnalytics();

const expandedId = ref(null);

const handleToggle = id => {
  expandedId.value = expandedId.value === id ? null : id;
};
const handleDelete = campaign => emit('delete', campaign);
const handleAnalytics = campaign => emit('analytics', campaign);
const handleEdit = campaign => emit('edit', campaign);
const handleViewDetails = campaign => emit('viewDetails', campaign);
</script>

<template>
  <div class="flex flex-col gap-4">
    <CampaignCard
      v-for="campaign in campaigns"
      :id="campaign.id"
      :key="campaign.id"
      :title="campaign.additional_attributes?.email_subject || campaign.title"
      :is-enabled="campaign.enabled"
      :status="campaign.campaign_status"
      :sender="campaign.sender"
      :inbox="campaign.inbox"
      :scheduled-at="campaign.scheduled_at"
      :delivery-report="campaign.delivery_report"
      :is-live-chat-type="isLiveChatType"
      :is-expanded="expandedId === campaign.id"
      :show-edit="showEdit"
      :show-delete="showDelete"
      :show-analytics="
        isEnterprise &&
        (canViewAnalytics || showPaywall) &&
        campaign.inbox?.channel_type === INBOX_TYPES.WHATSAPP &&
        ANALYTICS_CAMPAIGN_STATUSES.includes(campaign.campaign_status)
      "
      @toggle="handleToggle(campaign.id)"
      @edit="handleEdit(campaign)"
      @delete="handleDelete(campaign)"
      @analytics="handleAnalytics(campaign)"
      @view-details="handleViewDetails(campaign)"
    />
  </div>
</template>
