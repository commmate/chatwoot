<script setup>
import { useI18n } from 'vue-i18n';
import { computed, ref, watch } from 'vue';
import { agendaDates, plusDays, errorMessage } from './format';

const props = defineProps({
  calendar: { type: Object, required: true },
  serviceIds: { type: Array, required: true },
  load: { type: Function, required: true },
  initialDate: { type: String, required: true },
});
const start = defineModel({ type: String, required: true });
const first = ref(props.initialDate);
const slots = ref({});
const selected = ref('');
const loading = ref(false);
const { t, locale } = useI18n();
const { displayDay, displayTime } = agendaDates(locale);
const error = ref('');
const days = computed(() => Object.keys(slots.value));
const token = ref(0);
function select(day) {
  selected.value = day;
  start.value = '';
}
watch(
  [first, () => props.serviceIds, token],
  async (_, __, onCleanup) => {
    const controller = new AbortController();
    onCleanup(() => controller.abort());
    loading.value = true;
    error.value = '';
    slots.value = {};
    select('');
    try {
      const { data } = await props.load(
        { date: first.value, service_ids: props.serviceIds },
        controller.signal
      );
      if (!controller.signal.aborted) {
        slots.value = data;
        selected.value = days.value.find(day => data[day].length) || '';
      }
    } catch (e) {
      if (!controller.signal.aborted) error.value = errorMessage(e, t);
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  },
  { immediate: true }
);

function previous() {
  const day = plusDays(first.value, -7);
  first.value = day < props.calendar.today ? props.calendar.today : day;
}
</script>

<template>
  <section class="space-y-3">
    <h2 class="text-base font-semibold">{{ $t('AGENDA.TIME') }}</h2>
    <div class="flex items-center justify-between gap-1">
      <button
        type="button"
        class="flex size-9 items-center justify-center bg-n-alpha-2"
        :disabled="first <= calendar.today"
        :aria-label="$t('AGENDA.PREV')"
        @click="previous"
      >
        <span class="i-lucide-chevron-left size-4" />
      </button>
      <span class="text-sm font-medium">
        {{
          t('AGENDA.RANGE', {
            first: displayDay(first),
            last: displayDay(plusDays(first, 6)),
          })
        }}
      </span>
      <button
        type="button"
        class="flex size-9 items-center justify-center bg-n-alpha-2"
        :aria-label="$t('AGENDA.NEXT')"
        @click="first = plusDays(first, 7)"
      >
        <span class="i-lucide-chevron-right size-4" />
      </button>
    </div>
    <p v-if="loading" role="status">{{ $t('AGENDA.LOADING') }}</p>
    <p v-else-if="error" role="alert" class="text-n-ruby-11">
      {{ error }}
      <button type="button" class="underline" @click="token++">
        {{ $t('AGENDA.REFRESH') }}
      </button>
    </p>
    <template v-else>
      <div class="grid grid-cols-7 gap-1">
        <button
          v-for="day in days"
          :key="day"
          :disabled="!slots[day].length"
          type="button"
          :aria-pressed="day === selected"
          :aria-label="displayDay(day)"
          class="flex flex-col items-center gap-1 px-0 py-2 disabled:opacity-40"
          :class="
            day === selected
              ? 'bg-n-brand text-white'
              : 'bg-n-alpha-2 enabled:hover:bg-n-slate-4'
          "
          @click="select(day)"
        >
          <span class="text-xs">
            {{ displayDay(day, { weekday: 'short' }) }}
          </span>
          <strong class="text-base">{{ day.slice(-2) }}</strong>
        </button>
      </div>
      <p v-if="!selected" role="status" class="text-n-slate-11">
        {{ $t('AGENDA.NO_TIMES') }}
      </p>
      <div
        v-else
        class="grid max-h-60 grid-cols-4 gap-2 overflow-auto p-1 sm:grid-cols-5"
      >
        <button
          v-for="time in slots[selected]"
          :key="time"
          :aria-pressed="time === start"
          type="button"
          class="py-2 px-1 tabular-nums ring-1 ring-n-weak"
          :class="
            time === start ? 'bg-n-brand text-white' : 'hover:bg-n-alpha-2'
          "
          @click="start = time"
        >
          {{ displayTime(time, calendar.time_zone) }}
        </button>
      </div>
    </template>
  </section>
</template>
