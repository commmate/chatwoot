<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { agendaDates, errorMessage, plusDays } from './format';

const props = defineProps({
  listing: { type: Object, required: true },
  initialDate: { type: String, required: true },
  today: { type: String, required: true },
  load: { type: Function, required: true },
  fixedNights: { type: Number, default: null },
});
const range = defineModel({ type: Object, default: null });
const { t, locale } = useI18n();
const { displayDay } = agendaDates(locale);
const arrival = ref(range.value?.arrival || '');
const month = ref((arrival.value || props.initialDate).slice(0, 7));
const first = computed(() => month.value + '-01');
const days = computed(() => {
  const offset = new Date(first.value).getUTCDay();
  return Array.from({ length: 42 }, (_, i) =>
    plusDays(first.value, i - offset)
  );
});
const allowed = ref([]);
const pending = ref(true);
const error = ref('');
const choosingEnd = computed(() => !!arrival.value && !range.value);
const query = computed(() => ({
  date: first.value,
  service_id: props.listing.id,
  ...(choosingEnd.value && { arrival: arrival.value }),
}));
watch(
  query,
  async (params, _, onCleanup) => {
    const controller = new AbortController();
    onCleanup(() => controller.abort());
    pending.value = true;
    error.value = '';
    allowed.value = [];
    try {
      const { data } = await props.load(params, controller.signal);
      if (!controller.signal.aborted) allowed.value = data;
    } catch (e) {
      if (!controller.signal.aborted) error.value = errorMessage(e, t);
    } finally {
      if (!controller.signal.aborted) pending.value = false;
    }
  },
  { immediate: true }
);
function move(offset) {
  const date = new Date(first.value);
  date.setUTCMonth(date.getUTCMonth() + offset);
  month.value = date.toISOString().slice(0, 7);
}
function reset() {
  range.value = null;
  arrival.value = '';
}
function select(day) {
  if (range.value) reset();
  if (!arrival.value) {
    arrival.value = day;
    if (!props.fixedNights) return;
  }
  const departure = props.fixedNights ? plusDays(day, props.fixedNights) : day;
  const nights = (Date.parse(departure) - Date.parse(arrival.value)) / 86400000;
  range.value = {
    arrival: arrival.value,
    departure,
    nights,
    check_in: props.listing.check_in,
    check_out: props.listing.check_out,
  };
}
</script>

<template>
  <section class="space-y-3">
    <div class="grid grid-cols-2 gap-2">
      <div
        v-for="field in ['arrival', 'departure']"
        :key="field"
        class="rounded-xl border p-3"
        :class="
          (field === 'departure') === choosingEnd && !range
            ? 'border-n-brand bg-n-teal-2'
            : 'border-n-weak'
        "
      >
        <p class="text-xs text-n-slate-11">
          {{
            field === 'arrival' ? t('AGENDA.CHECK_IN') : t('AGENDA.CHECK_OUT')
          }}
        </p>
        <p class="font-semibold">
          {{
            field === 'arrival'
              ? arrival
                ? displayDay(arrival)
                : listing.check_in
              : range
                ? displayDay(range.departure)
                : listing.check_out
          }}
        </p>
        <p v-if="field === 'arrival' ? arrival : range" class="text-sm">
          {{ field === 'arrival' ? listing.check_in : listing.check_out }}
        </p>
      </div>
    </div>
    <div
      class="flex items-center justify-between gap-2 text-sm"
      aria-live="polite"
    >
      <span>{{
        range
          ? t('AGENDA.NIGHTS', range.nights)
          : choosingEnd
            ? t('AGENDA.PICK_DEPARTURE')
            : t('AGENDA.PICK_ARRIVAL')
      }}</span>
      <button
        v-if="arrival"
        type="button"
        class="text-n-brand underline"
        @click="reset"
      >
        {{ t('AGENDA.CHANGE_DATES') }}
      </button>
    </div>
    <template v-if="!range">
      <div class="flex items-center justify-between">
        <button
          type="button"
          :aria-label="t('AGENDA.PREV_MONTH')"
          :disabled="month <= today.slice(0, 7)"
          class="flex size-9 items-center justify-center rounded-lg border border-n-weak disabled:opacity-30"
          @click="move(-1)"
        >
          <span class="i-lucide-chevron-left size-4" />
        </button>
        <span class="font-semibold capitalize">{{
          displayDay(first, { month: 'long', year: 'numeric' })
        }}</span>
        <button
          type="button"
          :aria-label="t('AGENDA.NEXT_MONTH')"
          class="flex size-9 items-center justify-center rounded-lg border border-n-weak"
          @click="move(1)"
        >
          <span class="i-lucide-chevron-right size-4" />
        </button>
      </div>
      <p v-if="error" role="alert" class="text-sm text-n-ruby-11">
        {{ error }}
      </p>
      <div
        class="grid grid-cols-7 gap-y-1 text-center text-sm"
        :aria-busy="pending"
      >
        <span
          v-for="day in days.slice(0, 7)"
          :key="'w' + day"
          class="mb-1 text-xs text-n-slate-11"
        >
          {{ displayDay(day, { weekday: 'short' }) }}
        </span>
        <template v-for="day in days" :key="day">
          <button
            v-if="day.startsWith(month)"
            type="button"
            :disabled="!allowed.includes(day)"
            :aria-label="displayDay(day, { dateStyle: 'full' })"
            :aria-pressed="arrival === day"
            class="mx-auto flex h-10 w-full max-w-11 items-center justify-center rounded-lg tabular-nums enabled:hover:bg-n-teal-4"
            :class="
              arrival === day
                ? 'bg-n-brand text-white'
                : allowed.includes(day)
                  ? 'bg-n-teal-2 font-medium text-n-teal-11'
                  : 'text-n-slate-9 line-through'
            "
            @click="select(day)"
          >
            {{ Number(day.slice(-2)) }}
          </button>
          <span v-else aria-hidden="true" />
        </template>
      </div>
      <p
        v-if="!pending && !error && !allowed.some(day => day.startsWith(month))"
        role="status"
        class="text-sm text-n-slate-11"
      >
        {{ t('AGENDA.NO_NIGHTS') }}
      </p>
    </template>
  </section>
</template>
