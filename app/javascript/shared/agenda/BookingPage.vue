<script setup>
import { useI18n } from 'vue-i18n';
import { computed, ref, watch } from 'vue';
import axios from 'axios';
import VueHcaptcha from '@hcaptcha/vue3-hcaptcha';
import { defaultRegion, parseGuestPhone, regions } from './guestPhone';
import ServicePicker from './ServicePicker.vue';
import StayCapacity from './StayCapacity.vue';
import { validGuests } from './stayPricing';
import StayGuests from './StayGuests.vue';
import StayPicker from './StayPicker.vue';
import StaySummary from './StaySummary.vue';
import TimePicker from './TimePicker.vue';
import QuoteSummary from './QuoteSummary.vue';
import { agendaDates, summarize, errorMessage } from './format';

const props = defineProps({ calendar: { type: Object, default: null } });
const page = window.location.pathname.replace(/\/$/, '');
const key = 'agenda:' + page;
const blank = () => ({ guest_name: '', guest_phone: '', guest_email: '' });
const guest = ref(blank());
const useEmail = ref(false);
const error = ref('');
const region = ref(defaultRegion(props.calendar));
const phone = computed(() =>
  parseGuestPhone(guest.value.guest_phone, region.value)
);
const phoneError = ref(false);
const consent = ref(false);

function switchMethod() {
  useEmail.value = !useEmail.value;
  guest.value.guest_phone = '';
  guest.value.guest_email = '';
  phoneError.value = false;
  error.value = '';
}
function formatPhone() {
  if (!phone.value?.country) return;
  region.value = phone.value.country;
  guest.value.guest_phone = phone.value.formatNational();
}
const remember = ref(false);
const stored = ref(false);
const storageError = ref(false);
const services = computed(() =>
  (props.calendar?.services || []).filter(
    item => item.active !== false && (!item.stay || item.max_guests > 0)
  )
);
const selected = ref([]);
const lodging = ref(false);
const stay = computed(() =>
  services.value.find(item => item.stay && selected.value.includes(item.id))
);
const range = ref(null);
watch([useEmail, () => phone.value?.number, stay], () => {
  consent.value = false;
});
const guests = ref('');
const ready = computed(
  () => stay.value && range.value && validGuests(stay.value, guests.value)
);
const stayRequest = computed(() => ({
  ...range.value,
  guest_count: guests.value,
  rate_version: stay.value?.rate_version,
}));
const loadNights = (params, signal) =>
  axios.get(page + '/nights', { params, signal });
const provider = ref('any');
const providers = ref(null);
const matched = ref(null);
const revision = ref(0);
const start = ref('');
const review = ref(false);
const confirmed = ref(false);
const pending = ref(false);
const coupon = ref('');
const result = ref(null);
const { t, locale } = useI18n();
const { displayTime } = agendaDates(locale);
const captcha = ref(null);
const token = ref('');
const requestId = crypto.randomUUID();

const summary = computed(
  () =>
    (confirmed.value || review.value || !stay.value ? result.value : null) ||
    summarize(
      services.value.filter(service => selected.value.includes(service.id)),
      props.calendar.currency,
      range.value,
      guests.value,
      result.value
    )
);
const load = (params, signal) =>
  axios.get(page + '/slots', {
    params: { ...params, provider_key: provider.value },
    signal,
  });

function forget() {
  try {
    localStorage.removeItem(key);
    stored.value = false;
    remember.value = false;
    guest.value = blank();
    useEmail.value = false;
    phoneError.value = false;
  } catch {
    storageError.value = true;
  }
}

function saveDetails(details) {
  try {
    if (remember.value) localStorage.setItem(key, JSON.stringify(details));
    else localStorage.removeItem(key);
    stored.value = remember.value;
  } catch {
    storageError.value = true;
  }
}

try {
  const data = JSON.parse(localStorage.getItem(key));
  if (data) {
    useEmail.value = !data.guest_phone && !!data.guest_email;
    guest.value = {
      guest_name: data.guest_name,
      guest_phone: useEmail.value ? '' : data.guest_phone || '',
      guest_email: useEmail.value ? data.guest_email : '',
    };
    formatPhone();
    stored.value = true;
    remember.value = true;
  }
} catch {
  storageError.value = true;
}

function clearCoupon() {
  coupon.value = '';
  result.value = null;
  error.value = '';
}
watch(
  services,
  catalog => {
    clearCoupon();
    matched.value = null;
    guests.value = '';
    const requested = new URLSearchParams(window.location.search).get('stay');
    const listing = catalog.find(
      item => item.stay && String(item.id) === requested
    );
    const onlyStay = catalog.length === 1 && catalog[0].stay;
    selected.value = listing || onlyStay ? [(listing || catalog[0]).id] : [];
    review.value = false;
    confirmed.value = false;
  },
  { immediate: true }
);
watch([range, guests], () => {
  if (ready.value && !summary.value.subtotal_cents) clearCoupon();
});
watch(provider, () => {
  start.value = '';
});
watch(selected, async (ids, previous, onCleanup) => {
  start.value = '';
  if (!stay.value || !validGuests(stay.value, guests.value)) guests.value = '';
  if (
    !stay.value ||
    !services.value.some(item => item.stay && previous.includes(item.id))
  )
    clearCoupon();
  provider.value = 'any';
  providers.value = null;
  range.value = null;
  if (!ids.length || stay.value) return;
  const controller = new AbortController();
  onCleanup(() => controller.abort());
  try {
    const { data } = await axios.get(page + '/providers', {
      params: { service_ids: ids },
      signal: controller.signal,
    });
    if (controller.signal.aborted) return;
    providers.value = data;
    if (data.length === 1) provider.value = data[0].key;
  } catch (e) {
    if (!controller.signal.aborted) error.value = errorMessage(e, t);
  }
});

async function requestQuote() {
  pending.value = true;
  error.value = '';
  try {
    const { data } = await axios.post(page + '/quote', {
      coupon: coupon.value,
      ...(stay.value && stayRequest.value),
      service_ids: selected.value,
    });
    result.value = data;
    return true;
  } catch (e) {
    result.value = null;
    error.value = errorMessage(e, t);
    return false;
  } finally {
    pending.value = false;
  }
}

function goBack() {
  matched.value = null;
  review.value = false;
  window.scrollTo(0, 0);
  error.value = '';
  token.value = '';
}
async function book() {
  if (
    pending.value ||
    confirmed.value ||
    (coupon.value && !result.value?.coupon)
  )
    return;
  phoneError.value = !useEmail.value && !phone.value;
  if (phoneError.value) return;
  const details = {
    guest_name: guest.value.guest_name,
    ...(useEmail.value
      ? { guest_email: guest.value.guest_email }
      : { guest_phone: phone.value.number }),
  };
  const { subtotal_cents, total_cents, currency, duration } = summary.value;
  error.value = '';
  pending.value = true;
  try {
    const { data } = await axios.post(page, {
      ...details,
      ...(stay.value && { whatsapp_consent: !useEmail.value && consent.value }),
      service_ids: selected.value,
      ...(stay.value
        ? stayRequest.value
        : { starts_at: start.value, provider_key: matched.value.key }),
      request_id: requestId,
      coupon: summary.value.coupon,
      subtotal_cents,
      total_cents,
      currency,
      duration,
      h_captcha_client_response: token.value,
    });
    result.value = data;
    saveDetails(details);
    confirmed.value = true;
    window.scrollTo(0, 0);
  } catch (e) {
    if (e.response?.status === 409) {
      goBack();
      start.value = '';
      if (stay.value) {
        range.value = null;
        clearCoupon();
      }
      revision.value += 1;
    }
    if (e.response?.data?.error === 'invalid_coupon') clearCoupon();
    error.value = errorMessage(e, t);
    captcha.value?.reset();
    token.value = '';
  } finally {
    pending.value = false;
  }
}
async function continueBooking() {
  if (stay.value && (!ready.value || !(await requestQuote()))) return;
  if (!stay.value) {
    pending.value = true;
    error.value = '';
    try {
      const { data } = await axios.get(page + '/providers', {
        params: {
          service_ids: selected.value,
          provider_key: provider.value,
          starts_at: start.value,
        },
      });
      matched.value = data;
    } catch (e) {
      start.value = '';
      revision.value += 1;
      error.value = errorMessage(e, t);
      return;
    } finally {
      pending.value = false;
    }
  }
  review.value = true;
  window.scrollTo(0, 0);
}

function reload() {
  window.location.reload();
}
</script>

<template>
  <main
    class="min-h-screen bg-n-slate-2 px-3 py-6 text-n-slate-12 sm:px-6 sm:py-14"
  >
    <div
      v-if="!calendar || calendar.captcha_unavailable"
      role="alert"
      class="mx-auto max-w-lg rounded-2xl bg-n-solid-1 p-8"
    >
      {{
        calendar?.captcha_unavailable
          ? $t('AGENDA.CAPTCHA_UNAVAILABLE')
          : $t('AGENDA.UNAVAILABLE')
      }}
    </div>
    <div v-else class="mx-auto max-w-4xl">
      <header class="mb-6 flex items-center gap-3">
        <span
          class="flex size-12 shrink-0 items-center justify-center rounded-2xl bg-n-brand text-white"
        >
          <span class="i-lucide-calendar-days size-6" />
        </span>
        <div class="min-w-0">
          <h1 class="break-words text-xl font-semibold">{{ calendar.name }}</h1>
          <div class="flex items-center gap-1 text-sm text-n-slate-11">
            <span class="i-lucide-globe size-3.5" />
            {{ calendar.time_zone }}
          </div>
        </div>
        <button
          v-if="stored"
          class="ms-auto text-xs text-n-slate-11 underline"
          @click="forget"
        >
          {{ $t('AGENDA.FORGET') }}
        </button>
      </header>
      <section
        v-if="!services.length"
        role="status"
        class="rounded-2xl border border-n-weak bg-n-solid-1 px-6 py-12 text-center shadow-sm"
      >
        <span
          class="i-lucide-calendar-off mb-3 size-8 text-n-slate-10"
          aria-hidden="true"
        />
        <h2 class="text-lg font-semibold">{{ t('AGENDA.EMPTY_CATALOG') }}</h2>
        <p class="mt-2 text-n-slate-11">{{ t('AGENDA.EMPTY_CATALOG_HINT') }}</p>
      </section>
      <div v-else class="grid gap-5 md:grid-cols-[minmax(0,1fr)_320px]">
        <div
          class="min-w-0 rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-sm sm:p-6"
        >
          <div
            v-if="confirmed"
            class="flex flex-col items-center gap-4 py-8 text-center"
            role="status"
          >
            <span
              :class="stay ? 'i-lucide-clock' : 'i-lucide-circle-check'"
              class="size-12 text-n-brand"
            />
            <h2 class="text-xl font-semibold">
              {{ stay ? $t('AGENDA.STAY_CONFIRMED') : $t('AGENDA.CONFIRMED') }}
            </h2>
            <div v-if="!stay">
              {{ displayTime(start, calendar.time_zone, true) }}
            </div>
            <template v-else>
              <p class="text-n-slate-11">
                {{
                  consent && !useEmail
                    ? t('AGENDA.PENDING_WHATSAPP')
                    : t('AGENDA.REQUEST_PENDING')
                }}
              </p>
              <StaySummary :range="summary" />
            </template>
            <button
              type="button"
              class="text-n-brand underline"
              @click="reload"
            >
              {{ stay ? $t('AGENDA.STAY_BOOK_MORE') : $t('AGENDA.BOOK_MORE') }}
            </button>
          </div>
          <fieldset
            v-show="!review"
            :disabled="pending"
            class="min-w-0 space-y-6"
          >
            <ServicePicker
              v-model="selected"
              v-model:lodging="lodging"
              :services="services"
              :currency="calendar.currency"
            />
            <StayGuests
              v-if="stay"
              v-model="guests"
              :listing="stay"
              :currency="calendar.currency"
            />
            <StayPicker
              v-if="stay"
              :key="stay.id + '-' + revision"
              v-model="range"
              :today="calendar.today"
              :initial-date="calendar.today"
              :listing="stay"
              :load="loadNights"
            />
            <p
              v-else-if="selected.length && !providers && !error"
              role="status"
            >
              {{ t('AGENDA.LOADING') }}
            </p>
            <p v-else-if="providers?.length === 0" role="status">
              {{ t('AGENDA.NO_TIMES') }}
            </p>
            <p v-else-if="providers?.length === 1">
              {{ [t('AGENDA.PROVIDER'), providers[0].name].join(' · ') }}
            </p>
            <label v-else-if="providers?.length > 1">
              {{ $t('AGENDA.PROVIDER') }}
              <select
                v-model="provider"
                class="truncate !bg-origin-padding !bg-[position:right_0.875rem_center] !pr-10"
              >
                <option value="any">{{ $t('AGENDA.ANY_PROVIDER') }}</option>
                <option
                  v-for="item in providers"
                  :key="item.key"
                  :value="item.key"
                >
                  {{ item.name }}
                </option>
              </select>
            </label>
            <TimePicker
              v-if="providers?.length && !stay"
              :key="provider + revision"
              v-model="start"
              :initial-date="calendar.today"
              :calendar="calendar"
              :service-ids="selected"
              :load="load"
            />
          </fieldset>
          <form v-if="review && !confirmed" id="guest" @submit.prevent="book">
            <fieldset class="min-w-0" :disabled="pending">
              <button
                type="button"
                class="mb-3 flex items-center gap-1 px-0 text-n-slate-11"
                :disabled="pending"
                @click="goBack"
              >
                <span class="i-lucide-arrow-left size-4" />
                {{ $t('AGENDA.BACK') }}
              </button>
              <h2 class="mb-2 text-lg font-semibold">
                {{ stay ? $t('AGENDA.STAY_REVIEW') : $t('AGENDA.REVIEW') }}
              </h2>
              <p class="text-n-slate-11">
                {{
                  stay ? t('AGENDA.REQUEST_CONTACT') : $t('AGENDA.CONTACT_HINT')
                }}
              </p>
              <label>
                {{ $t('AGENDA.NAME') }}
                <input
                  v-model.trim="guest.guest_name"
                  type="text"
                  maxlength="120"
                  required
                  autocomplete="name"
                />
              </label>
              <div v-if="!useEmail">
                <label>
                  {{ $t('AGENDA.REGION') }}
                  <select
                    v-model="region"
                    class="truncate !bg-origin-padding !bg-[position:right_0.875rem_center] !pr-10"
                    autocomplete="country"
                    @change="phoneError = false"
                  >
                    <option
                      v-for="item in regions"
                      :key="item.code"
                      :value="item.code"
                    >
                      {{ t('AGENDA.REGION_DIAL', item) }}
                    </option>
                  </select>
                </label>
                <label>
                  {{ $t('AGENDA.PHONE') }}
                  <input
                    v-model.trim="guest.guest_phone"
                    autocomplete="tel"
                    type="tel"
                    maxlength="32"
                    required
                    :aria-invalid="phoneError"
                    :placeholder="$t('AGENDA.PHONE_HINT')"
                    @input="phoneError = false"
                    @blur="formatPhone"
                  />
                </label>
                <label
                  v-if="stay && calendar.messaging !== false"
                  class="flex items-start gap-2 text-sm"
                >
                  <input
                    v-model="consent"
                    type="checkbox"
                    class="mt-1 shrink-0"
                  />
                  <span>{{ t('AGENDA.REQUEST_CONSENT') }}</span>
                </label>
                <p
                  v-if="phoneError"
                  role="alert"
                  class="text-sm text-n-ruby-11"
                >
                  {{ $t('AGENDA.INVALID_PHONE') }}
                </p>
              </div>
              <label v-else>
                {{ $t('AGENDA.EMAIL') }}
                <input
                  v-model.trim="guest.guest_email"
                  type="email"
                  maxlength="254"
                  autocomplete="email"
                  required
                />
              </label>
              <button
                type="button"
                class="mb-4 text-sm font-medium text-n-brand"
                @click="switchMethod"
              >
                {{ useEmail ? $t('AGENDA.USE_PHONE') : $t('AGENDA.USE_EMAIL') }}
              </button>
              <label class="flex items-center gap-2">
                <input
                  v-model="remember"
                  type="checkbox"
                  class="size-4 accent-n-brand"
                />
                {{ $t('AGENDA.REMEMBER') }}
              </label>
            </fieldset>
            <VueHcaptcha
              v-if="calendar.site_key"
              ref="captcha"
              :language="locale === 'pt-BR' ? 'pt' : 'en'"
              class="mt-4"
              :sitekey="calendar.site_key"
              size="compact"
              @verify="token = $event"
              @expired="token = ''"
              @error="
                token = '';
                error = t('AGENDA.CAPTCHA_UNAVAILABLE');
              "
            />
          </form>
        </div>
        <aside
          class="h-fit space-y-5 rounded-2xl border border-n-weak bg-n-solid-1 p-5 shadow-sm md:sticky md:top-6"
        >
          <h2 class="font-semibold">
            {{ lodging ? $t('AGENDA.STAY_SUMMARY') : $t('AGENDA.SUMMARY') }}
          </h2>
          <p
            v-if="lodging && !confirmed"
            class="rounded-lg bg-n-amber-3 p-3 text-sm text-n-amber-11"
          >
            {{
              review && (useEmail || !consent)
                ? t('AGENDA.REQUEST_MANUAL')
                : t('AGENDA.REQUEST_INFO')
            }}
          </p>
          <div
            v-if="start"
            class="flex items-center gap-2 rounded-lg bg-n-teal-2 p-3 text-sm font-medium text-n-teal-11"
          >
            <span class="i-lucide-clock size-4" />
            {{ displayTime(start, calendar.time_zone, true) }}
          </div>
          <p v-if="providers?.length && !stay" class="text-sm text-n-slate-11">
            {{
              [
                $t('AGENDA.PROVIDER'),
                matched?.name ||
                  providers.find(item => item.key === provider)?.name ||
                  $t('AGENDA.ANY_PROVIDER'),
              ].join(' · ')
            }}
          </p>
          <StaySummary v-if="range && !confirmed" :range="range" />
          <StayCapacity
            v-if="stay?.max_guests && !range"
            :max-guests="stay.max_guests"
          />
          <p v-if="lodging && !ready" class="text-sm text-n-slate-11">
            {{
              range && !ready
                ? t('AGENDA.INVALID_PARTY', { max: stay.max_guests })
                : t('AGENDA.STAY_EMPTY')
            }}
          </p>
          <QuoteSummary v-else :quote="summary" show-items />
          <template v-if="!confirmed">
            <form
              v-if="summary.subtotal_cents"
              class="text-sm"
              @submit.prevent="requestQuote"
            >
              <label for="coupon">
                {{ $t('AGENDA.COUPON') }}
              </label>
              <div class="flex gap-2">
                <input
                  id="coupon"
                  v-model.trim="coupon"
                  class="no-margin min-w-0 flex-1 rounded-lg border border-n-weak px-3 py-2 uppercase"
                  type="text"
                  maxlength="32"
                  :disabled="pending || !!result?.coupon"
                  required
                />
                <button
                  v-if="result?.coupon"
                  type="button"
                  class="text-n-brand"
                  :disabled="pending"
                  @click="clearCoupon"
                >
                  {{ $t('AGENDA.REMOVE') }}
                </button>
                <button
                  v-else
                  type="submit"
                  class="bg-n-alpha-2"
                  :disabled="!coupon || pending"
                >
                  {{ $t('AGENDA.APPLY') }}
                </button>
              </div>
              <p
                v-if="coupon && !pending && !result?.coupon && !error"
                class="text-n-slate-11"
              >
                {{ t('AGENDA.COUPON_PENDING') }}
              </p>
            </form>
            <div v-if="error" role="alert" class="text-sm text-n-ruby-11">
              {{
                stay && error === t('AGENDA.CONFLICT')
                  ? t('AGENDA.STAY_CONFLICT')
                  : error
              }}
              <button
                v-if="error === t('AGENDA.CONFLICT')"
                class="underline"
                @click="reload"
              >
                {{ $t('AGENDA.REFRESH') }}
              </button>
            </div>
            <button
              v-if="!review"
              class="w-full bg-n-brand py-3 font-semibold text-white"
              :disabled="
                (stay ? !ready : !start) ||
                !selected.length ||
                pending ||
                (!!coupon && !result?.coupon)
              "
              @click="continueBooking"
            >
              {{ lodging ? $t('AGENDA.STAY_CONTINUE') : $t('AGENDA.CONTINUE') }}
            </button>
            <button
              v-else
              type="submit"
              form="guest"
              class="w-full bg-n-brand py-3 font-semibold text-white"
              :disabled="
                pending ||
                (!!calendar.site_key && !token) ||
                (!!coupon && !result?.coupon)
              "
            >
              {{ stay ? $t('AGENDA.STAY_CONFIRM') : $t('AGENDA.CONFIRM') }}
            </button>
          </template>
          <p v-if="storageError" role="status">{{ $t('AGENDA.STORAGE') }}</p>
        </aside>
      </div>
    </div>
  </main>
</template>
