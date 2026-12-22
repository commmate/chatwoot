<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/agenda';
import Button from 'next/button/Button.vue';

const props = defineProps({ event: { type: Object, required: true } });
const emit = defineEmits(['refresh']);
const { t } = useI18n();
const number = ref('');
const destination = ref(null);
const failed = ref(false);
const busy = ref(false);
const reasons = computed(() => ({
  unlinked: t('AGENDA.UNLINKED'),
  access: t('AGENDA.LOST_ACCESS'),
  subscription: t('AGENDA.NO_SUBSCRIPTION'),
  changed: t('AGENDA.CONTACT_CHANGED'),
  channel: t('AGENDA.CHANNEL_UNAVAILABLE'),
}));

async function resolve() {
  failed.value = false;
  busy.value = true;
  const path = 'events/' + props.event.id + '/destination';
  try {
    if (destination.value) {
      await api.save(path, { number: destination.value.number }, 'put');
      emit('refresh');
    } else {
      const { data } = await api.read(path, { number: number.value });
      destination.value = data;
    }
  } catch {
    failed.value = true;
    destination.value = null;
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <details class="w-full text-sm text-n-slate-11">
    <summary class="cursor-pointer">
      {{ event.linked ? t('AGENDA.LINKED') : t('AGENDA.UNLINKED') }}
    </summary>
    <p
      v-for="delivery in event.deliveries"
      :key="delivery.rule + delivery.due_at"
      class="my-2"
    >
      {{
        [
          delivery.rule,
          delivery.reason
            ? reasons[delivery.reason]
            : t('AGENDA.MESSAGE_CREATED'),
        ].join(' · ')
      }}
    </p>
    <p class="my-2">{{ t('AGENDA.LINK_HINT') }}</p>
    <p
      v-if="!event.linked && !event.completed_at && event.guest_name"
      class="mb-2 text-n-amber-11"
    >
      {{ t('AGENDA.LOCAL_VERIFY_HINT') }}
    </p>
    <form class="flex flex-wrap items-center gap-2" @submit.prevent="resolve">
      <input
        v-model="number"
        type="number"
        min="1"
        required
        class="!mb-0 !w-40"
        :aria-label="t('AGENDA.CONVERSATION_NUMBER')"
        :placeholder="t('AGENDA.CONVERSATION_NUMBER')"
        :disabled="busy"
        @input="destination = null"
      />
      <span v-if="destination">{{
        [destination.name, destination.inbox].join(' · ')
      }}</span>
      <Button
        size="sm"
        type="submit"
        :disabled="busy"
        :label="destination ? t('AGENDA.LINK') : t('AGENDA.CHECK')"
      />
      <span v-if="failed" role="alert" class="text-n-ruby-11">{{
        t('AGENDA.NO_DESTINATION')
      }}</span>
    </form>
  </details>
</template>
