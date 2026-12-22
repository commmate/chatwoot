<script setup>
import { computed, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import api from 'dashboard/api/agenda';
import { errorMessage } from 'shared/agenda/format';
import Button from 'next/button/Button.vue';
defineProps({ enabled: Boolean });

const { t } = useI18n();
const { route } = useAccount();
const calendar = ref(null);
const member = ref(null);
const selected = ref([]);
const original = ref([]);
const error = ref('');
const busy = ref(false);
const dirty = computed(
  () =>
    selected.value.length !== original.value.length ||
    selected.value.some(id => !original.value.includes(id))
);

onMounted(async () => {
  try {
    const { data } = await api.read(
      'agents/' + route.params.agentId + '/services'
    );
    calendar.value = data;
    member.value = data.member;
    selected.value = data.services
      .filter(item => item.assigned)
      .map(item => item.id);
    original.value = [...selected.value];
  } catch (e) {
    error.value = errorMessage(e, t);
  }
});

async function save() {
  error.value = '';
  busy.value = true;
  try {
    await api.save(
      'agents/' + member.value.user_id + '/services',
      { service_ids: selected.value },
      'put'
    );
    original.value = [...selected.value];
    useAlert(t('AGENDA.SAVED'));
  } catch (e) {
    error.value = errorMessage(e, t);
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <div>
    <p v-if="!member && !error" role="status">
      {{ t('AGENDA.LOADING_SETTINGS') }}
    </p>
    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    <form v-if="member" class="max-w-3xl" @submit.prevent="save">
      <div class="flex flex-wrap items-center justify-between gap-2 pb-3">
        <h2 class="m-0 text-heading-2 text-n-slate-12">
          {{ t('AGENDA.AGENT_SERVICES') }}
        </h2>
        <span
          class="rounded-md px-2 py-1 text-sm"
          :class="
            enabled
              ? 'bg-n-teal-3 text-n-teal-11'
              : 'bg-n-slate-3 text-n-slate-11'
          "
        >
          {{
            enabled ? t('AGENDA.ACCESS_ENABLED') : t('AGENDA.ACCESS_DISABLED')
          }}
        </span>
      </div>
      <p v-if="!enabled" class="text-body-main text-n-slate-11">
        {{ t('AGENDA.GRANT_HINT') }}
      </p>
      <p class="text-body-main text-n-slate-11">
        {{ t('AGENDA.ASSIGN_HINT') }}
      </p>
      <fieldset
        class="divide-y divide-n-weak border-y border-n-weak"
        :disabled="busy"
      >
        <legend class="sr-only">{{ t('AGENDA.AGENT_SERVICES') }}</legend>
        <p v-if="!calendar.services.length" class="py-4">
          {{ t('AGENDA.NO_SERVICES') }}
        </p>
        <label
          v-for="service in calendar.services"
          :key="service.id"
          class="flex cursor-pointer items-center gap-3 py-4 text-body-main"
        >
          <input
            v-model="selected"
            type="checkbox"
            class="size-4 shrink-0 accent-n-brand"
            :value="service.id"
          />
          <span class="flex-1 font-medium text-n-slate-12">{{
            service.name
          }}</span>
        </label>
      </fieldset>
      <div class="mt-5 flex flex-wrap items-center justify-between gap-3">
        <router-link
          :to="{ query: { tab: 'availability' } }"
          class="inline-flex items-center gap-1 text-body-main text-n-brand"
        >
          <span class="i-lucide-clock size-4" />
          {{ t('AGENDA.AGENT_AVAILABILITY') }}
        </router-link>
        <Button
          type="submit"
          :label="t('AGENDA.SAVE_SERVICES')"
          :disabled="busy || !dirty"
          :is-loading="busy"
        />
      </div>
    </form>
  </div>
</template>
