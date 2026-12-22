<script setup>
import { computed, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import api from 'dashboard/api/agenda';
import { errorMessage } from 'shared/agenda/format';
import TabBar from 'next/tabbar/TabBar.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import PropertyCalendars from './PropertyCalendars.vue';
import StayMessaging from './StayMessaging.vue';
import AgendaSettings from './AgendaSettings.vue';

const { t } = useI18n();
const { accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const route = useRoute();
const router = useRouter();
const calendar = ref(null);
const error = ref('');
const tabs = computed(() => [
  { key: 'SERVICES', label: t('AGENDA.SERVICES') },
  { key: 'HOURS', label: t('AGENDA.BUSINESS_HOURS') },
  { key: 'COUPONS', label: t('AGENDA.COUPONS') },
  { key: 'BOOKING', label: t('AGENDA.BOOKING') },
  ...(isCloudFeatureEnabled('commmate_booking_messages')
    ? [{ key: 'MESSAGES', label: t('AGENDA.STAY_MESSAGES') }]
    : []),
]);
const active = computed(() =>
  Math.max(
    0,
    tabs.value.findIndex(tab => tab.key.toLowerCase() === route.query.tab)
  )
);
const section = computed(() => tabs.value[active.value]);
const property = computed(
  () => section.value.key === 'SERVICES' && route.query.property
);

async function refresh() {
  error.value = '';
  try {
    const { data } = await api.read('settings');
    calendar.value = data;
  } catch (e) {
    error.value = errorMessage(e, t);
  }
}
onMounted(refresh);
</script>

<template>
  <SettingsLayout
    :is-loading="!calendar && !error"
    :loading-message="t('AGENDA.LOADING_SETTINGS')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('AGENDA.TITLE')"
        :description="t('AGENDA.SETTINGS_HINT')"
      >
        <template #tabs>
          <div class="max-w-full overflow-x-auto p-1">
            <TabBar
              :tabs="tabs"
              :initial-active-tab="active"
              @tab-changed="
                tab => router.push({ query: { tab: tab.key.toLowerCase() } })
              "
            />
          </div>
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <p v-if="error" role="alert">{{ error }}</p>
      <template v-else-if="calendar">
        <router-link
          v-if="
            section.key === 'SERVICES' && !property && calendar.manage_agents
          "
          :to="accountScopedRoute('agent_list')"
          class="mb-4 inline-flex items-center gap-1 text-body-main text-n-brand"
        >
          <span class="i-lucide-square-user size-4" />
          {{ t('AGENDA.ASSIGN_LINK') }}
        </router-link>
        <PropertyCalendars
          v-if="property"
          :key="property"
          :calendar="calendar"
        />
        <StayMessaging v-else-if="section.key === 'MESSAGES'" />
        <AgendaSettings
          v-else
          :key="section.key"
          :section="section.key"
          :heading="section.label"
          :calendar="calendar"
          @saved="refresh"
        />
      </template>
    </template>
  </SettingsLayout>
</template>
