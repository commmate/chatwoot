<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import axios from 'axios';
import VueHcaptcha from '@hcaptcha/vue3-hcaptcha';
import StayPicker from './StayPicker.vue';
import TimePicker from './TimePicker.vue';
import { agendaDates, displayDuration, errorMessage } from './format';

const props = defineProps({ calendar: { type: Object, required: true } });
const { t, locale } = useI18n();
const { displayTime, displayStay } = agendaDates(locale);
const path = window.location.pathname.replace(/\/$/, '');
const headers = { 'X-Booking-Token': window.location.hash.slice(1) };
window.history.replaceState(null, '', path + window.location.search);
const booking = ref(null);
const operation = ref('');
const provider = ref('');
const start = ref('');
const range = ref(null);
const matched = ref(null);
const busy = ref(false);
const error = ref('');
const result = ref('');
const isStay = ref(false);
const challenge = ref(null);
const token = ref('');
const serviceIds = [];
const changed = computed(() =>
  booking.value?.nights
    ? range.value && range.value.arrival !== booking.value.arrival
    : start.value &&
      (provider.value !== 'any' || matched.value) &&
      (provider.value !== booking.value.provider_key ||
        Date.parse(start.value) !== Date.parse(booking.value.starts_at))
);
const proposedProvider = computed(() =>
  provider.value === 'any'
    ? matched.value?.name
    : booking.value.providers.find(p => p.key === provider.value)?.name
);
watch([provider, start], async ([key, time], previous, onCleanup) => {
  matched.value = null;
  if (!time || key !== 'any') return;
  const controller = new AbortController();
  onCleanup(() => controller.abort());
  try {
    const { data } = await axios.get(path + '/slots', {
      headers,
      signal: controller.signal,
      params: {
        provider_key: key,
        starts_at: time,
        revision: booking.value.revision,
      },
    });
    if (!controller.signal.aborted) matched.value = data;
  } catch (e) {
    if (!controller.signal.aborted) error.value = errorMessage(e, t);
  }
});
function select(action) {
  operation.value = action;
  token.value = '';
  error.value = '';
  result.value = '';
  start.value = '';
  range.value = null;
  provider.value =
    (booking.value?.providers?.length === 1 &&
      booking.value.providers[0].key) ||
    booking.value?.providers?.find(
      item => item.key === booking.value.provider_key
    )?.key ||
    'any';
}
async function refresh() {
  try {
    if (!headers['X-Booking-Token']) throw new Error();
    const { data } = await axios.get(path + '/details', { headers });
    booking.value = data;
    isStay.value = !!data.nights;
  } catch {
    booking.value = null;
    error.value = t('AGENDA.INVALID_LINK');
  }
}
function handleNewLink() {
  if (window.location.hash) window.location.reload();
}
onMounted(() => {
  window.addEventListener('hashchange', handleNewLink);
  refresh();
});
onUnmounted(() => window.removeEventListener('hashchange', handleNewLink));
const load = ({ date }, signal) =>
  axios.get(path + '/slots', {
    headers,
    signal,
    params: {
      date,
      provider_key: booking.value.nights ? undefined : provider.value,
      revision: booking.value.revision,
    },
  });
async function confirm() {
  if (
    busy.value ||
    !operation.value ||
    (operation.value === 'reschedule' && !changed.value)
  )
    return;
  busy.value = true;
  error.value = '';
  try {
    await axios.post(
      path,
      {
        operation: operation.value,
        revision: booking.value.revision,
        ...(booking.value.nights
          ? range.value
          : {
              provider_key: matched.value?.key || provider.value,
              starts_at: start.value,
            }),
        h_captcha_client_response: token.value,
      },
      { headers }
    );
    const cancelled = operation.value === 'cancel';
    select('');
    if (cancelled) {
      booking.value = null;
      result.value = isStay.value
        ? t('AGENDA.STAY_CANCELLED')
        : t('AGENDA.CANCELLED');
    } else {
      await refresh();
      result.value = isStay.value ? t('AGENDA.STAY_MOVED') : t('AGENDA.MOVED');
    }
  } catch (e) {
    if ([404, 409].includes(e.response?.status)) {
      select('');
      await refresh();
      if (booking.value)
        error.value = isStay.value
          ? t('AGENDA.STAY_CONFLICT')
          : t('AGENDA.CHANGE_CONFLICT');
    } else {
      error.value = errorMessage(e, t);
      token.value = '';
      challenge.value?.reset();
    }
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <main class="min-h-screen bg-n-slate-2 px-3 py-8 text-n-slate-12 sm:py-14">
    <section
      class="mx-auto max-w-lg space-y-5 rounded-2xl border border-n-weak bg-n-solid-1 p-5 sm:p-7"
    >
      <header class="flex items-center gap-3">
        <span class="i-lucide-calendar-check size-7 text-n-brand" />
        <h1 class="text-xl font-semibold">
          {{ isStay ? t('AGENDA.STAY_MANAGE') : t('AGENDA.MANAGE') }}
        </h1>
      </header>
      <p
        v-if="result"
        role="status"
        class="rounded-lg bg-n-teal-3 p-3 text-n-teal-11"
      >
        {{ result }}
      </p>
      <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
      <p v-if="!booking && !result && !error">
        {{ t('AGENDA.LOADING_BOOKING') }}
      </p>
      <template v-if="booking">
        <div class="space-y-2 break-words rounded-xl bg-n-alpha-1 p-4">
          <p class="font-semibold">{{ booking.name }}</p>
          <p>
            {{
              [
                booking.services.join(' + '),
                booking.nights
                  ? t('AGENDA.NIGHTS', booking.nights)
                  : displayDuration(booking.duration, locale),
              ].join(' · ')
            }}
          </p>
          <p v-if="booking.guest_count">
            {{ t('AGENDA.GUESTS', booking.guest_count) }}
          </p>
          <p v-if="!booking.nights">
            {{
              t('AGENDA.WITH_PROVIDER', {
                name: booking.provider || t('AGENDA.REMOVED'),
              })
            }}
          </p>
          <p class="font-medium">
            {{
              t('AGENDA.RANGE', {
                first: displayTime(booking.starts_at, booking.time_zone, true),
                last: displayTime(
                  booking.ends_at,
                  booking.time_zone,
                  !!booking.nights
                ),
              })
            }}
          </p>
          <p class="text-sm text-n-slate-11">{{ booking.time_zone }}</p>
        </div>
        <p
          v-if="booking.requested_dates"
          class="rounded-lg bg-n-amber-3 p-3 text-n-amber-11"
        >
          {{ t('AGENDA.REQUEST_DATES', displayStay(booking.requested_dates)) }}
        </p>
        <p v-if="calendar.captcha_unavailable" role="alert">
          {{ t('AGENDA.CAPTCHA_UNAVAILABLE') }}
        </p>
        <div v-else-if="!operation" class="flex flex-wrap gap-3">
          <button
            v-if="
              !booking.requested_dates &&
              (booking.nights || booking.providers.length)
            "
            type="button"
            class="flex-1 bg-n-brand px-4 py-3 text-white"
            @click="select('reschedule')"
          >
            {{ isStay ? t('AGENDA.CHANGE_DATES') : t('AGENDA.RESCHEDULE') }}
          </button>
          <button
            type="button"
            class="bg-n-ruby-3 px-4 py-3 text-n-ruby-11"
            @click="select('cancel')"
          >
            {{
              isStay
                ? t('AGENDA.STAY_CANCEL_BOOKING')
                : t('AGENDA.CANCEL_BOOKING')
            }}
          </button>
        </div>
        <form v-else @submit.prevent="confirm">
          <fieldset class="min-w-0 space-y-4" :disabled="busy">
            <template v-if="operation === 'reschedule'">
              <template v-if="booking.nights">
                <p>
                  {{
                    t('AGENDA.MOVE_STAY', {
                      length: t('AGENDA.NIGHTS', booking.nights),
                    })
                  }}
                </p>
                <StayPicker
                  v-model="range"
                  :listing="booking"
                  :fixed-nights="booking.nights"
                  :today="booking.today"
                  :initial-date="booking.arrival"
                  :load="load"
                />
              </template>
              <template v-else>
                <p v-if="booking.providers.length === 1">
                  {{
                    [t('AGENDA.PROVIDER'), booking.providers[0].name].join(
                      ' · '
                    )
                  }}
                </p>
                <label v-else>
                  {{ t('AGENDA.PROVIDER') }}
                  <select
                    v-model="provider"
                    class="truncate !bg-origin-padding !bg-[position:right_0.875rem_center] !pr-10"
                    @change="start = ''"
                  >
                    <option value="any">{{ $t('AGENDA.ANY_PROVIDER') }}</option>
                    <option
                      v-for="item in booking.providers"
                      :key="item.key"
                      :value="item.key"
                    >
                      {{ item.name }}
                    </option>
                  </select>
                </label>
                <TimePicker
                  :key="provider"
                  v-model="start"
                  :service-ids="serviceIds"
                  :calendar="booking"
                  :initial-date="booking.date"
                  :load="load"
                />
                <p
                  v-if="changed"
                  class="rounded-lg bg-n-teal-3 p-3 text-n-teal-11"
                >
                  {{
                    t('AGENDA.NEW_TIME', {
                      name: proposedProvider,
                      time: displayTime(start, booking.time_zone, true),
                    })
                  }}
                </p>
                <p v-else class="text-sm text-n-slate-11">
                  {{ t('AGENDA.CHANGE_HINT') }}
                </p>
              </template>
            </template>
            <p v-else>
              {{
                isStay
                  ? t('AGENDA.STAY_CANCEL_QUESTION')
                  : t('AGENDA.CANCEL_QUESTION')
              }}
            </p>
            <VueHcaptcha
              v-if="calendar.site_key"
              ref="challenge"
              :language="locale === 'pt-BR' ? 'pt' : 'en'"
              :sitekey="calendar.site_key"
              size="compact"
              @verify="token = $event"
              @expired="token = ''"
              @error="
                token = '';
                error = t('AGENDA.CAPTCHA_UNAVAILABLE');
              "
            />
            <div class="flex flex-wrap items-center gap-3">
              <button
                class="px-3 py-2 text-n-slate-11"
                type="button"
                @click="select('')"
              >
                {{ t('AGENDA.BACK') }}
              </button>
              <button
                class="flex-1 px-3 py-3 text-white disabled:opacity-40"
                :class="operation === 'cancel' ? 'bg-n-ruby-9' : 'bg-n-brand'"
                type="submit"
                :disabled="
                  busy ||
                  (operation === 'reschedule' && !changed) ||
                  (!!props.calendar.site_key && !token)
                "
              >
                {{
                  operation === 'cancel'
                    ? t('AGENDA.CONFIRM_CANCEL')
                    : isStay
                      ? t('AGENDA.REQUEST_CHANGE')
                      : t('AGENDA.CONFIRM_CHANGE')
                }}
              </button>
            </div>
          </fieldset>
        </form>
      </template>
    </section>
  </main>
</template>
