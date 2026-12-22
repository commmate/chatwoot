<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import api from 'dashboard/api/agenda';
import { errorMessage } from 'shared/agenda/format';
import Button from 'next/button/Button.vue';
import WeekView from './WeekView.vue';
import EventForm from './EventForm.vue';

const { t } = useI18n();
const calendar = ref(null);
const date = ref('');
const error = ref('');
const adding = ref('');
const revision = ref(0);
const actions = computed(() => [
  { key: 'meeting', icon: 'i-lucide-video', label: t('AGENDA.MEETING') },
  {
    key: 'appointment',
    icon: 'i-lucide-calendar-check',
    label: t('AGENDA.APPOINTMENT'),
  },
  { key: 'event', icon: 'i-lucide-plus', label: t('AGENDA.NEW') },
]);

async function refresh() {
  error.value = '';
  try {
    const { data } = await api.read('calendar');
    calendar.value = data;
    if (!date.value) date.value = data.today;
    revision.value += 1;
  } catch (e) {
    error.value = errorMessage(e, t);
  }
}

function created(day) {
  adding.value = '';
  date.value = day;
  revision.value += 1;
  useAlert(t('AGENDA.SAVED'));
}
onMounted(refresh);
</script>

<template>
  <div class="flex-1 min-w-0 overflow-auto bg-n-surface-1 text-sm">
    <div class="mx-auto max-w-6xl px-4 pb-20 pt-6 sm:px-8">
      <p v-if="error" role="alert">
        {{ error }}
        <Button ghost :label="t('AGENDA.REFRESH')" @click="refresh" />
      </p>
      <template v-if="calendar">
        <header class="mb-6 flex flex-wrap items-center gap-3">
          <div class="me-auto">
            <h1 class="text-heading-1 text-n-slate-12">
              {{ t('AGENDA.TITLE') }}
            </h1>
            <span class="flex items-center gap-1 text-xs text-n-slate-11">
              <span class="i-lucide-globe size-3.5" />
              {{ calendar.time_zone }}
            </span>
          </div>
          <div class="flex flex-wrap gap-1">
            <Button
              v-for="action in actions"
              :key="action.key"
              size="sm"
              :icon="action.icon"
              :label="action.label"
              :slate="action.key !== 'event'"
              :outline="action.key !== 'event'"
              @click="adding = action.key"
            />
          </div>
        </header>
        <WeekView
          :key="revision"
          v-model="date"
          :calendar="calendar"
          @add="adding = 'event'"
          @refresh="refresh"
        />
        <EventForm
          v-if="adding"
          :initial-kind="adding"
          :calendar="calendar"
          :date="date"
          @close="adding = ''"
          @created="created"
          @refresh="refresh"
        />
      </template>
    </div>
  </div>
</template>
