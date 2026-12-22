<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import { startingRate } from 'shared/agenda/stayPricing';
import StayPricingFields from './StayPricingFields.vue';
import { amount, toCents, ratesFor } from './stayRates';
import StayCapacity from 'shared/agenda/StayCapacity.vue';
import ShiftEditor from './ShiftEditor.vue';
import { money, displayDuration, errorMessage } from 'shared/agenda/format';

const props = defineProps({
  calendar: { type: Object, required: true },
  heading: { type: String, required: true },
  section: { type: String, required: true },
});
const emit = defineEmits(['saved']);
const { t, locale } = useI18n();
const service = ref(null);
const coupon = ref(null);
const confirm = ref(false);
const shifts = ref(
  (props.calendar.business_hours || []).map(row => ({ ...row }))
);
const unrestricted = ref(props.calendar.business_hours == null);
const zone = ref(props.calendar.time_zone);
const zones = [
  ...new Set([zone.value, 'UTC', ...Intl.supportedValuesOf('timeZone')]),
];
const published = ref(props.calendar.published);
const slug = ref(props.calendar.slug);
const normalized = computed(() =>
  slug.value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
);
const url = computed(
  () => window.location.origin + '/book/' + normalized.value
);
const copyable = computed(
  () =>
    published.value &&
    props.calendar.booking_path === '/book/' + normalized.value
);
async function copy() {
  try {
    await navigator.clipboard.writeText(url.value);
    useAlert(t('AGENDA.COPIED'));
  } catch {
    useAlert(url.value);
  }
}
const error = ref('');
const busy = ref(false);
const providers = ids =>
  props.calendar.providers
    .filter(m => ids.includes(m.id))
    .map(m => m.name)
    .join(', ');
function editService(
  item = { name: '', duration: 30, price_cents: null, provider_ids: [] }
) {
  service.value = {
    stay: false,
    active: true,
    check_in: '15:00',
    check_out: '11:00',
    max_guests: null,
    ...item,
    price: amount(item.price_cents),
    pricing_mode: item.pricing_mode || 'flat',
    included_guests: item.included_guests ?? 1,
    extraPrice: amount(item.extra_guest_cents),
    tiers: (item.guest_rates || []).map(amount),
  };
  confirm.value = false;
  error.value = '';
}

async function save(path, data, method) {
  busy.value = true;
  error.value = '';
  try {
    await api.save(path, data, method);
    service.value = null;
    coupon.value = null;
    emit('saved');
    useAlert(t('AGENDA.SAVED'));
  } catch (e) {
    error.value =
      props.section === 'HOURS' && e.response?.status === 422
        ? t('AGENDA.INVALID_HOURS')
        : errorMessage(e, t);
  } finally {
    busy.value = false;
  }
}
function saveHours() {
  save(
    'business_hours',
    { shifts: shifts.value, unrestricted: unrestricted.value },
    'put'
  );
}

function saveService() {
  const { id, name, duration, price, stay, check_in, check_out, max_guests } =
    service.value;
  const capacity = max_guests === '' ? null : max_guests;
  if (
    stay &&
    (service.value.active ||
      capacity !== null ||
      service.value.pricing_mode !== 'flat') &&
    (!Number.isInteger(capacity) || capacity < 1 || capacity > 2147483647)
  ) {
    error.value = t('AGENDA.INVALID_CAPACITY');
    return;
  }
  const rates = stay
    ? ratesFor(service.value)
    : { price_cents: toCents(price) };
  if (!rates || Number.isNaN(rates.price_cents)) {
    error.value = t('AGENDA.INVALID_RATES');
    return;
  }
  save(
    id ? 'services/' + id : 'services',
    {
      name,
      ...rates,
      active: service.value.active,
      ...(stay
        ? { stay, check_in, check_out, max_guests: capacity }
        : { duration }),
    },
    id ? 'patch' : 'post'
  );
}
function saveCoupon() {
  const { id, code, percentage, usage_limit, active } = coupon.value;
  save(
    id ? 'coupons/' + id : 'coupons',
    { code, percentage, usage_limit, active },
    id ? 'patch' : 'post'
  );
}
</script>

<template>
  <section class="max-w-4xl space-y-4">
    <header class="flex items-center justify-between">
      <h2 class="m-0 text-heading-2 text-n-slate-12">{{ heading }}</h2>
      <Button
        v-if="section === 'SERVICES' && !service"
        icon="i-lucide-plus"
        :label="t('AGENDA.ADD_SERVICE')"
        @click="editService()"
      />
      <Button
        v-if="section === 'COUPONS' && !coupon"
        icon="i-lucide-plus"
        :label="t('AGENDA.ADD_COUPON')"
        @click="
          coupon = { code: '', percentage: 10, usage_limit: 1, active: true }
        "
      />
    </header>
    <template v-if="section === 'SERVICES'">
      <form
        v-if="service"
        class="rounded-xl border border-n-weak bg-n-solid-1 p-5"
        @submit.prevent="saveService"
      >
        <label>
          {{ t('AGENDA.NAME') }}
          <input
            v-model.trim="service.name"
            type="text"
            maxlength="80"
            required
          />
        </label>
        <label>
          {{ t('AGENDA.SERVICE_TYPE') }}
          <select v-model="service.stay" :disabled="!!service.id">
            <option :value="false">{{ t('AGENDA.APPOINTMENT') }}</option>
            <option :value="true">{{ t('AGENDA.STAY') }}</option>
          </select>
        </label>
        <div v-if="service.stay" class="grid grid-cols-2 gap-3">
          <label>
            {{ t('AGENDA.CHECK_IN') }}
            <input v-model="service.check_in" type="time" required />
          </label>
          <label>
            {{ t('AGENDA.CHECK_OUT') }}
            <input v-model="service.check_out" type="time" required />
          </label>
        </div>
        <StayPricingFields
          v-if="service.stay"
          v-model="service"
          :currency="calendar.currency"
        />
        <div v-else class="grid grid-cols-2 gap-3">
          <label>
            {{ t('AGENDA.DURATION') }}
            <input
              v-model.number="service.duration"
              type="number"
              min="1"
              max="1440"
              required
            />
          </label>
          <label>
            {{ t('AGENDA.PRICE', { currency: calendar.currency }) }}
            <input
              v-model.trim="service.price"
              type="text"
              inputmode="decimal"
              pattern="[0-9]{1,8}([.,][0-9]{1,2})?"
            />
          </label>
        </div>
        <p class="mb-4 text-body-main text-n-slate-11">
          {{
            service.stay
              ? t('AGENDA.STAY_HELP', { zone: calendar.time_zone })
              : t('AGENDA.ASSIGN_HELP')
          }}
        </p>
        <label class="mb-4 flex items-center gap-2">
          <input
            v-model="service.active"
            type="checkbox"
            class="size-4 accent-n-brand"
          />
          {{ t('AGENDA.OFFER_PUBLICLY') }}
        </label>
        <p v-if="confirm" role="alert">{{ t('AGENDA.DELETE_SERVICE') }}</p>
        <div class="flex gap-2">
          <Button
            v-if="
              service.id &&
              (!service.provider_ids.length || calendar.manage_agents)
            "
            ruby
            :ghost="!confirm"
            type="button"
            :disabled="busy"
            :label="t('AGENDA.DELETE')"
            @click="
              confirm
                ? save('services/' + service.id, {}, 'delete')
                : (confirm = true)
            "
          />
          <Button
            slate
            ghost
            type="button"
            class="ms-auto"
            :label="t('AGENDA.CANCEL')"
            @click="
              service = null;
              error = '';
            "
          />
          <Button
            v-if="!confirm"
            type="submit"
            :label="t('AGENDA.SAVE')"
            :disabled="busy"
          />
        </div>
      </form>
      <template v-else>
        <p v-if="!calendar.services.length">{{ t('AGENDA.NO_SERVICES') }}</p>
        <article
          v-for="item in calendar.services"
          :key="item.id"
          class="flex flex-wrap items-center gap-4 rounded-xl border border-n-weak bg-n-solid-1 p-4"
        >
          <div class="min-w-32 flex-1 break-words">
            <strong>{{ item.name }}</strong>
            <span
              v-if="item.stay && !item.max_guests"
              class="block text-sm text-n-amber-11"
            >
              {{ t('AGENDA.MISSING_CAPACITY') }}
            </span>
            <span
              v-else-if="item.active === false"
              class="ms-2 rounded-md bg-n-alpha-2 px-2 py-1 text-xs text-n-slate-11"
            >
              {{ t('AGENDA.STAFF_ONLY_SERVICE') }}
            </span>
            <div class="text-n-slate-11">
              {{ item.stay ? t('AGENDA.STAY') : providers(item.provider_ids) }}
            </div>
            <StayCapacity
              v-if="item.max_guests"
              :max-guests="item.max_guests"
            />
          </div>
          <span>
            {{
              item.stay
                ? t('AGENDA.STAY_HOURS', item)
                : displayDuration(item.duration, locale)
            }}
          </span>
          <span class="font-medium">
            <span
              v-if="['tiered', 'extra'].includes(item.pricing_mode)"
              class="me-1"
            >
              {{ t('AGENDA.FROM_RATE') }}
            </span>
            {{
              startingRate(item) === null
                ? t('AGENDA.UNPRICED')
                : startingRate(item) === 0
                  ? t('AGENDA.FREE')
                  : money(startingRate(item), calendar.currency)
            }}
            <span v-if="item.stay && startingRate(item)">
              {{ t('AGENDA.PER_NIGHT') }}
            </span>
          </span>
          <router-link
            v-if="item.stay"
            :to="{ query: { property: item.id } }"
            class="inline-flex items-center gap-1 text-sm font-medium text-n-brand hover:underline"
          >
            <span class="i-lucide-calendar-arrow-down size-4" />
            {{ t('AGENDA.UNIT_IMPORT') }}
          </router-link>
          <Button
            slate
            ghost
            icon="i-lucide-pencil"
            :label="t('AGENDA.EDIT')"
            @click="editService(item)"
          />
        </article>
      </template>
    </template>
    <template v-if="section === 'COUPONS'">
      <form
        v-if="coupon"
        class="rounded-xl border border-n-weak bg-n-solid-1 p-5"
        @submit.prevent="saveCoupon"
      >
        <label>
          {{ t('AGENDA.COUPON') }}
          <input
            v-model.trim="coupon.code"
            class="uppercase"
            type="text"
            pattern="[a-zA-Z0-9_\-]{3,32}"
            :disabled="!!coupon.id"
            required
          />
          <span class="help-text">
            {{ t('AGENDA.CODE_HINT') }}
          </span>
        </label>
        <div class="mt-3 grid grid-cols-2 gap-3">
          <label>
            {{ t('AGENDA.PERCENT') }}
            <input
              v-model.number="coupon.percentage"
              type="number"
              min="1"
              max="100"
              required
            />
          </label>
          <label>
            {{ t('AGENDA.LIMIT') }}
            <input
              v-model.number="coupon.usage_limit"
              type="number"
              :min="coupon.uses || 1"
              max="2147483647"
              required
            />
          </label>
        </div>
        <label class="flex items-center gap-2">
          <input v-model="coupon.active" type="checkbox" />
          {{ t('AGENDA.ACTIVE') }}
        </label>
        <div class="flex justify-end gap-2">
          <Button
            slate
            ghost
            type="button"
            :label="t('AGENDA.CANCEL')"
            @click="
              coupon = null;
              error = '';
            "
          />
          <Button type="submit" :label="t('AGENDA.SAVE')" :disabled="busy" />
        </div>
      </form>
      <template v-else>
        <p v-if="!calendar.coupons.length">{{ t('AGENDA.NO_COUPONS') }}</p>
        <article
          v-for="item in calendar.coupons"
          :key="item.id"
          class="flex flex-wrap items-center gap-4 rounded-xl border border-n-weak bg-n-solid-1 p-4"
        >
          <div class="min-w-28 flex-1 break-words">
            <strong>{{ item.code }}</strong>
            <div class="text-n-slate-11">
              {{ item.active ? t('AGENDA.ACTIVE') : t('AGENDA.INACTIVE') }}
            </div>
          </div>
          <span>
            {{ t('AGENDA.RATE', { percent: item.percentage }) }}
          </span>
          <span>
            {{ t('AGENDA.USES', { used: item.uses, limit: item.usage_limit }) }}
          </span>
          <Button
            ghost
            slate
            icon="i-lucide-pencil"
            :label="t('AGENDA.EDIT')"
            @click="coupon = { ...item }"
          />
        </article>
      </template>
    </template>
    <form v-if="section === 'HOURS'" @submit.prevent="saveHours">
      <p class="text-n-slate-11">{{ t('AGENDA.HOURS_HINT') }}</p>
      <p class="mb-4 text-n-slate-11">
        {{ [t('AGENDA.ZONE'), calendar.time_zone].join(' · ') }}
      </p>
      <label class="mb-4 flex items-center gap-2">
        <input v-model="unrestricted" type="checkbox" :disabled="busy" />
        <span>{{ t('AGENDA.UNRESTRICTED') }}</span>
      </label>
      <ShiftEditor v-model="shifts" :busy="busy" :unrestricted="unrestricted" />
    </form>
    <form
      v-if="section === 'BOOKING'"
      class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5"
      @submit.prevent="
        save(
          'calendar',
          { time_zone: zone, published, slug: normalized },
          'put'
        )
      "
    >
      <label>
        {{ t('AGENDA.ZONE') }}
        <select v-model="zone">
          <option v-for="name in zones" :key="name">{{ name }}</option>
        </select>
        <span class="help-text">
          {{ t('AGENDA.ZONE_HINT') }}
        </span>
      </label>
      <label>
        {{ t('AGENDA.SLUG') }}
        <input
          v-model.trim="slug"
          name="slug"
          type="text"
          required
          maxlength="64"
          minlength="3"
          @change="slug = normalized"
        />
      </label>
      <label class="flex items-center gap-2">
        <input v-model="published" type="checkbox" />
        {{ t('AGENDA.PUBLISH') }}
      </label>
      <p class="text-sm text-n-slate-11">
        {{ t('AGENDA.CAPTCHA_SETUP') }}
        <span :class="{ 'text-n-ruby-11': calendar.captcha_unavailable }">
          {{
            calendar.captcha_unavailable
              ? t('AGENDA.CAPTCHA_MISSING')
              : calendar.captcha_configured
                ? t('AGENDA.CAPTCHA_ENABLED')
                : t('AGENDA.CAPTCHA_LOCAL')
          }}
        </span>
      </p>
      <div
        class="flex flex-wrap items-center gap-3 rounded-lg bg-n-alpha-1 p-3"
      >
        <a
          v-if="copyable"
          class="break-all text-n-brand"
          :href="url"
          target="_blank"
          rel="noopener noreferrer"
        >
          {{ url }}
        </a>
        <span v-else class="break-all text-n-slate-11">{{ url }}</span>
        <Button
          v-if="copyable"
          size="sm"
          slate
          outline
          type="button"
          icon="i-lucide-copy"
          :label="t('AGENDA.COPY')"
          @click="copy"
        />
      </div>
      <p class="text-sm text-n-slate-11">{{ t('AGENDA.SLUG_HINT') }}</p>
      <Button type="submit" :disabled="busy" :label="t('AGENDA.SAVE')" />
    </form>
    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
  </section>
</template>
