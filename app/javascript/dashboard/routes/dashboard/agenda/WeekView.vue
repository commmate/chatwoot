<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import StayReview from './StayReview.vue';
import BookingCompletion from './BookingCompletion.vue';
import BookingMessages from './BookingMessages.vue';
import api from 'dashboard/api/agenda';
import Button from 'next/button/Button.vue';
import {
  agendaDates,
  kindLabels,
  plusDays,
  errorMessage,
  money,
} from 'shared/agenda/format';

const props = defineProps({ calendar: { type: Object, required: true } });
const emit = defineEmits(['add', 'refresh']);
const date = defineModel({ type: String, required: true });
const { t, locale } = useI18n();
const { displayDay, displayTime } = agendaDates(locale);
const events = ref([]);
const error = ref('');
const busy = ref(false);
const filter = ref('');
const reviewing = ref(false);
const deleting = ref(null);
const first = computed(() =>
  plusDays(date.value, -((new Date(date.value).getUTCDay() + 6) % 7))
);
const days = computed(() =>
  Array.from({ length: 7 }, (_, index) => plusDays(first.value, index))
);
const toDay = instant =>
  new Date(instant).toLocaleDateString('sv-SE', {
    timeZone: props.calendar.time_zone,
  });
const providerName = id =>
  props.calendar.providers.find(member => member.id === id)?.name ||
  t('AGENDA.REMOVED');
const kinds = computed(() => kindLabels(t));
const labels = {
  event: 'bg-n-slate-3 text-n-slate-11',
  appointment: 'bg-n-teal-3 text-n-teal-11',
  meeting: 'bg-n-iris-3 text-n-iris-11',
  stay_request: 'bg-n-amber-3 text-n-amber-11',
  block: 'bg-n-amber-3 text-n-amber-11',
};
const groups = computed(() => {
  if (reviewing.value) {
    const byDay = new Map();
    events.value.forEach(event => {
      const day = toDay(event.starts_at);
      if (!byDay.has(day)) byDay.set(day, { day, entries: [] });
      byDay.get(day).entries.push(event);
    });
    return Array.from(byDay.values());
  }
  return days.value.map(day => ({
    day,
    entries: events.value.filter(
      event =>
        (!filter.value || event.account_user_id === filter.value) &&
        ((event.quote?.nights &&
          day >= toDay(event.starts_at) &&
          day <= toDay(event.ends_at)) ||
          toDay(event.starts_at) === day ||
          (day === first.value && toDay(event.starts_at) < day))
    ),
  }));
});
function jump(day) {
  date.value = day;
  document.getElementById('day-' + day)?.scrollIntoView({ block: 'nearest' });
}
watch(
  [first, reviewing],
  async ([day, pending], _, onCleanup) => {
    const controller = new AbortController();
    onCleanup(() => controller.abort());
    error.value = '';
    busy.value = true;
    events.value = [];
    try {
      const { data } = await api.read(
        'events',
        pending ? { pending: true } : { date: day },
        controller.signal
      );
      if (!controller.signal.aborted) events.value = data;
    } catch (e) {
      if (!controller.signal.aborted) error.value = errorMessage(e, t);
    } finally {
      if (!controller.signal.aborted) busy.value = false;
    }
  },
  { immediate: true }
);

async function remove(id) {
  try {
    await api.delete('events/' + id);
    events.value = events.value.filter(event => event.id !== id);
  } catch (e) {
    error.value = errorMessage(e, t);
  }
}
</script>

<template>
  <section>
    <button
      v-if="calendar.pending_count"
      class="mb-3 inline-flex items-center gap-2 rounded-lg bg-n-amber-3 px-3 py-2 text-n-amber-11"
      :aria-pressed="reviewing"
      @click="reviewing = !reviewing"
    >
      <span
        :class="reviewing ? 'i-lucide-arrow-left' : 'i-lucide-clock'"
        class="size-4"
      />
      {{
        reviewing
          ? t('AGENDA.CALENDAR')
          : t('AGENDA.PENDING_COUNT', calendar.pending_count)
      }}
    </button>
    <template v-if="!reviewing">
      <div class="mb-4 flex flex-wrap items-center gap-2">
        <Button
          slate
          outline
          :label="t('AGENDA.TODAY')"
          @click="date = calendar.today"
        />
        <Button
          slate
          ghost
          icon="i-lucide-chevron-left"
          :aria-label="t('AGENDA.PREV')"
          @click="date = plusDays(date, -7)"
        />
        <label
          class="relative cursor-pointer rounded-lg focus-within:ring-2 focus-within:ring-n-brand"
        >
          {{ displayDay(date, { month: 'long', year: 'numeric' }) }}
          <input
            type="date"
            :value="date"
            :aria-label="t('AGENDA.CALENDAR')"
            class="no-margin absolute inset-0 w-full opacity-0"
            @click="$event.target.showPicker?.()"
            @change="date = $event.target.value || date"
          />
        </label>
        <Button
          slate
          ghost
          icon="i-lucide-chevron-right"
          :aria-label="t('AGENDA.NEXT')"
          @click="date = plusDays(date, 7)"
        />
        <Button
          slate
          ghost
          icon="i-lucide-refresh-cw"
          :aria-label="t('AGENDA.REFRESH')"
          @click="emit('refresh')"
        />
        <div v-if="calendar.admin" class="ms-auto w-44">
          <select
            v-model="filter"
            :aria-label="t('AGENDA.PROVIDER')"
            class="!mb-0"
          >
            <option value="">{{ t('AGENDA.ALL') }}</option>
            <option
              v-for="member in calendar.providers"
              :key="member.id"
              :value="member.id"
            >
              {{ member.name }}
            </option>
          </select>
        </div>
      </div>
      <div
        class="mb-7 grid grid-cols-7 gap-1 rounded-2xl border border-n-weak bg-n-solid-1 p-1 sm:gap-2 sm:p-2"
      >
        <button
          v-for="group in groups"
          :key="group.day"
          :aria-pressed="date === group.day"
          :aria-label="displayDay(group.day)"
          class="flex flex-col items-center gap-1 rounded-xl px-0 py-2 sm:py-3"
          :class="
            date === group.day
              ? 'bg-n-brand text-white'
              : 'text-n-slate-11 hover:bg-n-alpha-2'
          "
          @click="jump(group.day)"
        >
          <span class="text-xs">
            {{ displayDay(group.day, { weekday: 'short' }) }}
          </span>
          <span class="text-lg font-semibold">
            {{ group.day.slice(-2) }}
          </span>
          <span class="flex h-1 gap-1">
            <span
              v-for="entry in group.entries.slice(0, 3)"
              :key="entry.id"
              class="size-1 rounded-full bg-current"
            />
          </span>
        </button>
      </div>
    </template>
    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    <div
      v-else-if="!busy && groups.every(group => !group.entries.length)"
      class="flex flex-col items-center gap-3 py-16 text-center"
    >
      <span class="i-lucide-calendar-plus size-10 text-n-slate-10" />
      <h2 class="font-semibold">{{ t('AGENDA.EMPTY') }}</h2>
      <p class="text-n-slate-11">{{ t('AGENDA.EMPTY_HINT') }}</p>
      <Button
        icon="i-lucide-plus"
        :label="t('AGENDA.NEW')"
        @click="emit('add')"
      />
    </div>
    <template v-else>
      <div v-for="{ day, entries } in groups" :id="'day-' + day" :key="day">
        <h2
          v-if="entries.length"
          class="mb-3 mt-6 flex items-center gap-2 font-semibold"
        >
          {{
            displayDay(day, { weekday: 'long', month: 'long', day: 'numeric' })
          }}
          <span v-if="day === calendar.today" class="text-xs text-n-brand">
            {{ t('AGENDA.TODAY') }}
          </span>
        </h2>
        <article
          v-for="event in entries"
          :key="event.id"
          class="mb-2 flex flex-wrap items-center gap-3 rounded-xl border border-n-weak bg-n-solid-1 p-4 sm:gap-6"
        >
          <div class="w-24 text-base font-semibold tabular-nums">
            {{
              displayTime(
                event.starts_at,
                calendar.time_zone,
                toDay(event.starts_at) !== day
              )
            }}
            <div class="text-sm font-normal text-n-slate-11">
              {{
                displayTime(
                  event.ends_at,
                  calendar.time_zone,
                  toDay(event.ends_at) !== day
                )
              }}
            </div>
          </div>
          <div class="flex-1 min-w-40 space-y-1 break-words">
            <div class="flex flex-wrap items-center gap-2">
              <span
                class="rounded-md px-2 py-1 text-xs font-medium"
                :class="labels[event.kind]"
              >
                {{
                  event.kind === 'stay_request'
                    ? event.previous_dates
                      ? t('AGENDA.DATE_REQUEST')
                      : t('AGENDA.PENDING_STAY')
                    : event.kind === 'block'
                      ? t('AGENDA.BLOCKED')
                      : event.quote?.nights
                        ? t('AGENDA.STAY')
                        : kinds[event.kind]
                }}
              </span>
              <strong class="font-semibold">{{ event.title }}</strong>
            </div>
            <div class="text-n-slate-11">
              {{
                [
                  event.guest_name,
                  event.contact_name !== event.guest_name && event.contact_name,
                  event.guest_phone,
                  event.guest_email,
                  event.location,
                ]
                  .filter(Boolean)
                  .join(' · ')
              }}
            </div>
          </div>
          <div class="text-sm">
            {{
              event.quote?.nights
                ? t('AGENDA.NIGHTS', event.quote.nights)
                : providerName(event.account_user_id)
            }}
            <div v-if="event.quote?.guest_count">
              {{ t('AGENDA.GUESTS', event.quote.guest_count) }}
            </div>
            <div v-if="event.quote?.subtotal_cents" class="text-n-slate-11">
              {{ money(event.quote.total_cents, event.quote.currency) }}
              {{ event.quote.coupon }}
            </div>
          </div>
          <Button
            v-if="event.kind !== 'stay_request' && !event.completed_at"
            slate
            ghost
            icon="i-lucide-trash-2"
            :aria-label="t('AGENDA.DELETE')"
            @click="deleting = event.id"
          />
          <p
            v-if="event.import_conflict"
            class="flex w-full items-center gap-2 rounded-lg bg-n-ruby-2 p-3 text-n-ruby-11"
            role="alert"
          >
            <span class="i-lucide-calendar-x size-4 shrink-0" />{{
              t('AGENDA.IMPORT_CONFLICT')
            }}
          </p>
          <StayReview
            v-if="event.notices?.length || event.kind === 'stay_request'"
            :event="event"
            @refresh="emit('refresh')"
          />
          <BookingCompletion
            v-if="event.kind === 'appointment'"
            :event="event"
            :messaging="calendar.messaging"
            @refresh="emit('refresh')"
          />
          <BookingMessages
            v-if="
              calendar.messaging &&
              (event.kind === 'appointment' ||
                (event.kind === 'stay_request' && !event.previous_dates))
            "
            :event="event"
            @refresh="emit('refresh')"
          />
          <div
            v-if="deleting === event.id"
            class="flex w-full flex-wrap items-center justify-end gap-2"
          >
            {{ t('AGENDA.DELETE_EVENT') }}
            <Button
              ghost
              slate
              :label="t('AGENDA.CANCEL')"
              @click="deleting = null"
            />
            <Button
              ruby
              :label="t('AGENDA.DELETE')"
              @click="remove(event.id)"
            />
          </div>
        </article>
      </div>
    </template>
  </section>
</template>
