<script setup>
import { useI18n } from 'vue-i18n';
import { agendaDates } from './format';

defineProps({ range: { type: Object, required: true } });
const { locale, t } = useI18n();
const { displayDay } = agendaDates(locale);
</script>

<template>
  <div
    class="space-y-2 rounded-xl bg-n-teal-2 p-3 text-start text-sm text-n-teal-11"
  >
    <p class="flex flex-wrap justify-between gap-2">
      <span>{{ t('AGENDA.CHECK_IN') }}</span>
      <strong>{{
        [displayDay(range.arrival), range.check_in].join(' · ')
      }}</strong>
    </p>
    <p class="flex flex-wrap justify-between gap-2">
      <span>{{ t('AGENDA.CHECK_OUT') }}</span>
      <strong>{{
        [displayDay(range.departure), range.check_out].join(' · ')
      }}</strong>
    </p>
  </div>
</template>
