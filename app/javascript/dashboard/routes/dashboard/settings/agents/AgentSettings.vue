<script setup>
import { computed, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import AgentAPI from 'dashboard/api/agents';
import SettingIntroBanner from 'dashboard/components/widgets/SettingIntroBanner.vue';
import EditAgent from './EditAgent.vue';
import AgentPermissions from './AgentPermissions.vue';
import AgentAvailability from './AgentAvailability.vue';
import AgentServices from '../agenda/AgentServices.vue';

const route = useRoute();
const router = useRouter();
const { t } = useI18n();
const { accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const currentId = useMapGetter('getCurrentUserID');
const agent = ref(null);
const loading = ref(true);
const showAgenda = computed(() => isCloudFeatureEnabled('commmate_agenda'));
const tabs = computed(() => [
  { key: 'general', name: t('AGENT_MGMT.SETTINGS.GENERAL') },
  { key: 'permissions', name: t('AGENT_MGMT.LIST.AVAILABLE_PERMISSIONS') },
  ...(showAgenda.value
    ? [
        { key: 'agenda', name: t('AGENDA.AGENT_SERVICES') },
        { key: 'availability', name: t('AGENDA.AGENT_AVAILABILITY') },
      ]
    : []),
]);
const index = computed(() =>
  Math.max(
    0,
    tabs.value.findIndex(tab => tab.key === route.query.tab)
  )
);
const own = computed(() => agent.value.id === currentId.value);
const enabled = computed(
  () =>
    agent.value.role === 'administrator' ||
    agent.value.access_permissions.includes('agenda_manage')
);
function select(tab) {
  router.push({ query: { tab: tabs.value[tab].key } });
}
function saved({ availability, ...changes }) {
  Object.assign(agent.value, changes);
  if (availability) agent.value.availability_status = availability;
}
// SettingsWrapper remounts this page for another agent or account, retaining
// the independent drafts only for tab changes within this membership.
onMounted(async () => {
  const id = Number(route.params.agentId);
  try {
    const { data } = await AgentAPI.get();
    agent.value = data.find(item => item.id === id);
  } catch {
    agent.value = null;
  } finally {
    loading.value = false;
  }
});
</script>

<template>
  <div class="w-full min-w-0">
    <router-link
      :to="accountScopedRoute('agent_list')"
      class="inline-flex items-center gap-1 text-body-main text-n-slate-11 hover:text-n-brand"
    >
      <span class="i-lucide-arrow-left size-4" />{{
        t('AGENT_MGMT.SETTINGS.BACK')
      }}
    </router-link>
    <p v-if="loading" role="status">{{ t('AGENT_MGMT.LOADING') }}</p>
    <p v-else-if="!agent" role="alert">
      {{ t('AGENT_MGMT.SETTINGS.UNAVAILABLE') }}
    </p>
    <template v-else>
      <SettingIntroBanner :header-title="agent.name" class="-mx-6">
        <template #meta>
          <bdi class="truncate">{{ agent.email }}</bdi>
        </template>
        <woot-tabs
          class="relative top-px [&_ul]:flex-wrap [&_ul]:gap-x-4 [&_ul]:p-0 [&_li]:!mx-0"
          :index="index"
          :border="false"
          @change="select"
        >
          <woot-tabs-item
            v-for="(tab, i) in tabs"
            :key="tab.key"
            :index="i"
            :name="tab.name"
            :show-badge="false"
            tabindex="0"
            :aria-current="index === i ? 'page' : undefined"
            is-compact
            @keydown.enter.prevent="select(i)"
            @keydown.space.prevent="select(i)"
          />
        </woot-tabs>
      </SettingIntroBanner>
      <div class="pt-6">
        <EditAgent
          v-show="index === 0"
          :id="agent.id"
          :name="agent.name"
          :email="agent.email"
          :provider="agent.provider"
          :type="agent.role"
          :availability="agent.availability_status"
          :read-only="own"
          @saved="saved"
        />
        <AgentPermissions
          v-show="index === 1"
          :key="agent.role"
          :agent="agent"
          :read-only="own"
          @saved="saved"
        />
        <AgentServices
          v-if="showAgenda"
          v-show="index === 2"
          :enabled="enabled"
        />
        <AgentAvailability
          v-if="showAgenda"
          v-show="index === 3"
          :enabled="enabled"
        />
      </div>
    </template>
  </div>
</template>
