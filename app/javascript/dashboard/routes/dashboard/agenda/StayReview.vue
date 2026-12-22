<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { agendaDates } from 'shared/agenda/format';
import api from 'dashboard/api/agenda';
import Button from 'next/button/Button.vue';
const props = defineProps({ event: { type: Object, required: true } });
const emit = defineEmits(['refresh']);
const { t, locale } = useI18n();
const { displayStay } = agendaDates(locale);
const checked = ref(false);
const declining = ref(false);
const saving = ref(false);
const error = ref('');
async function decide(decision) {
  if (saving.value) return;
  saving.value = true;
  try {
    await api.save('events/' + props.event.id + '/review', {
      decision,
      channels_checked: checked.value,
    });
    emit('refresh');
  } catch (e) {
    error.value =
      e.response?.data?.error === 'coupon_changed'
        ? t('AGENDA.COUPON_CHANGED')
        : t('AGENDA.REVIEW_FAILED');
  } finally {
    saving.value = false;
  }
}
function noticeText({ stage, state }) {
  const names = {
    receipt: t('AGENDA.NOTICE_RECEIPT'),
    confirmation: t('AGENDA.NOTICE_CONFIRMATION'),
    email: t('AGENDA.NOTICE_EMAIL'),
    consent: t('AGENDA.NOTICE_CONSENT'),
    sender: t('AGENDA.NOTICE_SENDER'),
    recipient: t('AGENDA.NOTICE_RECIPIENT'),
    subscription: t('AGENDA.NOTICE_SUBSCRIPTION'),
    template: t('AGENDA.NOTICE_TEMPLATE'),
    changed: t('AGENDA.NOTICE_CHANGED'),
    failed: t('AGENDA.NOTICE_FAILED'),
    sent: t('AGENDA.NOTICE_SENT'),
    queued: t('AGENDA.NOTICE_QUEUED'),
    unknown: t('AGENDA.NOTICE_UNKNOWN'),
  };
  return [names[stage], names[state]].join(' · ');
}
</script>

<template>
  <div class="w-full space-y-2 text-sm">
    <div
      v-if="event.kind === 'stay_request'"
      class="space-y-3 rounded-lg bg-n-amber-2 p-3"
    >
      <p class="font-medium">
        {{ t('AGENDA.STAY_PERIOD', displayStay(event.quote)) }}
      </p>
      <p v-if="event.previous_dates">
        {{ t('AGENDA.PREVIOUS_DATES', displayStay(event.previous_dates)) }}
      </p>
      <label class="flex items-start gap-2">
        <input
          v-model="checked"
          class="mt-1 shrink-0"
          type="checkbox"
          :disabled="saving || event.import_conflict"
        />
        {{ t('AGENDA.CHANNEL_CHECK') }}
      </label>
      <div v-if="!declining" class="flex flex-wrap gap-2">
        <Button
          :disabled="!checked || saving || event.import_conflict"
          :label="t('AGENDA.ACCEPT_STAY')"
          @click="decide('confirm')"
        />
        <Button
          ruby
          ghost
          :disabled="saving"
          :label="t('AGENDA.DECLINE')"
          @click="declining = true"
        />
      </div>
      <div v-else class="flex flex-wrap items-center gap-2">
        {{ t('AGENDA.RELEASE_HINT') }}
        <Button
          slate
          ghost
          :label="t('AGENDA.BACK')"
          :disabled="saving"
          @click="declining = false"
        />
        <Button
          ruby
          :label="t('AGENDA.RELEASE')"
          :disabled="saving"
          @click="decide('decline')"
        />
      </div>
      <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    </div>
    <p
      v-for="(notice, i) in event.notices"
      :key="i"
      class="flex items-start gap-2 text-n-slate-11"
    >
      <span class="i-lucide-message-circle mt-0.5 size-4 shrink-0" />
      <span>{{ noticeText(notice) }}</span>
    </p>
  </div>
</template>
