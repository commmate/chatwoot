<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import api from 'dashboard/api/agenda';
import { errorMessage } from 'shared/agenda/format';
import { useRoute } from 'vue-router';
import ShiftEditor from '../agenda/ShiftEditor.vue';

defineProps({ enabled: Boolean });
const path = 'agents/' + useRoute().params.agentId + '/availability';
const { t } = useI18n();
const schedule = ref(null);
const busy = ref(false);
const error = ref('');
onMounted(async () => {
  try {
    schedule.value = (await api.read(path)).data;
  } catch (e) {
    error.value = errorMessage(e, t);
  }
});
async function save() {
  busy.value = true;
  error.value = '';
  try {
    await api.save(path, { shifts: schedule.value.shifts }, 'put');
    useAlert(t('AGENDA.SAVED'));
  } catch (e) {
    error.value =
      e.response?.status === 422
        ? t('AGENDA.INVALID_HOURS')
        : errorMessage(e, t);
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <div class="max-w-3xl">
    <h2 class="mb-2 text-heading-2 text-n-slate-12">
      {{ t('AGENDA.AGENT_AVAILABILITY') }}
    </h2>
    <p v-if="!enabled" class="text-body-main text-n-amber-11">
      {{ t('AGENDA.GRANT_HINT') }}
    </p>
    <p class="text-body-main text-n-slate-11">{{ t('AGENDA.HOURS_HINT') }}</p>
    <p v-if="!schedule && !error" role="status">
      {{ t('AGENDA.LOADING_SETTINGS') }}
    </p>

    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    <form v-if="schedule" @submit.prevent="save">
      <p class="mb-4 text-n-slate-11">
        {{ [t('AGENDA.ZONE'), schedule.time_zone].join(' · ') }}
      </p>
      <ShiftEditor v-model="schedule.shifts" :busy="busy" />
    </form>
  </div>
</template>
