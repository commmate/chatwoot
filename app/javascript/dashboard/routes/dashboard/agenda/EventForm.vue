<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import ServicePicker from 'shared/agenda/ServicePicker.vue';
import StayGuests from 'shared/agenda/StayGuests.vue';
import { validGuests } from 'shared/agenda/stayPricing';
import StayPicker from 'shared/agenda/StayPicker.vue';
import TimePicker from 'shared/agenda/TimePicker.vue';
import QuoteSummary from 'shared/agenda/QuoteSummary.vue';
import { kindLabels, summarize, errorMessage } from 'shared/agenda/format';

const props = defineProps({
  calendar: { type: Object, required: true },
  date: { type: String, required: true },
  initialKind: { type: String, required: true },
});
const emit = defineEmits(['close', 'created', 'refresh']);
const { t } = useI18n();
const dialog = ref(null);
const kinds = computed(() => kindLabels(t));
const kind = ref(props.initialKind);
const enabledProviders = computed(() =>
  props.calendar.providers.filter(item => item.enabled)
);
const title = ref('');
const location = ref('');
const provider = ref(
  props.initialKind === 'appointment' ? 'any' : props.calendar.member_id
);
const dateTime = ref(props.date + 'T09:00');
const minutes = ref(30);
const selected = ref([]);
const range = ref(null);
const block = ref(false);
const start = ref('');
const contact = ref(null);
const query = ref('');
const contacts = ref([]);
const error = ref('');
const saving = ref(false);
const searching = ref(false);
const revision = ref(0);
const appointment = computed(() => kind.value === 'appointment');
const services = computed(() =>
  props.calendar.services.filter(s =>
    s.stay
      ? !!s.max_guests
      : enabledProviders.value.some(member =>
          s.provider_ids.includes(member.id)
        )
  )
);
const stay = computed(() =>
  services.value.find(item => item.stay && selected.value.includes(item.id))
);
const guests = ref('');
const ready = computed(
  () =>
    stay.value &&
    range.value &&
    (block.value || validGuests(stay.value, guests.value))
);
const loadNights = (params, signal) =>
  api.read('events/nights', params, signal);
const providerOptions = computed(() =>
  enabledProviders.value.filter(
    member =>
      !appointment.value ||
      services.value.every(
        s =>
          !selected.value.includes(s.id) || s.provider_ids.includes(member.id)
      )
  )
);
const quote = computed(() =>
  summarize(
    services.value.filter(s => selected.value.includes(s.id)),
    props.calendar.currency,
    range.value,
    guests.value
  )
);
const load = (params, signal) =>
  api.read('events/slots', { ...params, provider_id: provider.value }, signal);
onMounted(() => dialog.value.showModal());
watch(selected, () => {
  range.value = null;
  block.value = false;
  if (!stay.value || !validGuests(stay.value, guests.value)) guests.value = '';
  if (!providerOptions.value.some(item => item.id === provider.value))
    provider.value = 'any';
  start.value = '';
});
watch(provider, () => {
  start.value = '';
});
watch(kind, () => {
  provider.value = appointment.value ? 'any' : props.calendar.member_id;
  selected.value = [];
  start.value = '';
  error.value = '';
});
watch(query, (value, _, onCleanup) => {
  contacts.value = [];
  searching.value = !!value;
  if (!value) return;
  const controller = new AbortController();
  const timer = setTimeout(async () => {
    try {
      const { data } = await api.read(
        'events/contacts',
        { q: value },
        controller.signal
      );
      contacts.value = data;
    } catch (e) {
      if (!controller.signal.aborted) error.value = errorMessage(e, t);
    } finally {
      if (!controller.signal.aborted) searching.value = false;
    }
  }, 250);
  onCleanup(() => {
    clearTimeout(timer);
    controller.abort();
  });
});
async function submit() {
  saving.value = true;
  error.value = '';
  const { currency, total_cents, subtotal_cents, duration } = quote.value;
  try {
    const { data } = await api.save('events', {
      kind: stay.value && block.value ? 'block' : kind.value,
      title: title.value,
      location: location.value,
      provider_id: stay.value ? undefined : provider.value,
      contact_id: kind.value === 'event' ? null : contact.value?.id,
      ...(appointment.value
        ? {
            ...(stay.value ? range.value : { starts_at: start.value }),
            ...(stay.value &&
              !block.value && {
                guest_count: guests.value,
                rate_version: stay.value.rate_version,
              }),
            duration,
            service_ids: selected.value,
            currency,
            total_cents,
            subtotal_cents,
          }
        : { starts_at: dateTime.value, duration: minutes.value }),
    });
    emit(
      'created',
      new Date(data.starts_at).toLocaleDateString('sv-SE', {
        timeZone: props.calendar.time_zone,
      })
    );
  } catch (e) {
    error.value = errorMessage(e, t);
    if (e.response?.status === 409) {
      if (stay.value) {
        error.value = t('AGENDA.STAY_CONFLICT');
        emit('refresh');
      }
      start.value = '';
      range.value = null;
      revision.value += 1;
    }
  } finally {
    saving.value = false;
  }
}
</script>

<template>
  <dialog
    ref="dialog"
    class="m-auto w-full max-w-lg rounded-2xl border border-n-weak bg-n-solid-1 p-5 text-n-slate-12 shadow-xl backdrop:bg-black/40"
    aria-labelledby="event-heading"
    @cancel="emit('close')"
  >
    <form @submit.prevent="submit">
      <h2 id="event-heading" class="text-lg font-semibold">
        {{ t('AGENDA.NEW') }}
      </h2>
      <p class="text-n-slate-11">{{ calendar.time_zone }}</p>
      <div class="grid grid-cols-2 gap-3">
        <label>
          {{ t('AGENDA.TYPE') }}
          <select v-model="kind">
            <option v-for="(name, type) in kinds" :key="type" :value="type">
              {{ name }}
            </option>
          </select>
        </label>
        <label v-if="!stay">
          {{ t('AGENDA.PROVIDER') }}
          <select
            v-model="provider"
            :disabled="!calendar.admin && !appointment"
          >
            <option v-if="appointment" value="any">
              {{ t('AGENDA.ANY_PROVIDER') }}
            </option>
            <option
              v-for="item in providerOptions"
              :key="item.id"
              :value="item.id"
            >
              {{ item.name }}
            </option>
          </select>
        </label>
      </div>
      <div v-if="appointment" class="mb-4 space-y-4">
        <ServicePicker
          v-model="selected"
          :services="services"
          :currency="calendar.currency"
        />
        <template v-if="selected.length">
          <template v-if="stay">
            <label class="flex items-center gap-2">
              <input
                v-model="block"
                type="checkbox"
                class="size-4 accent-n-brand"
              />
              {{ t('AGENDA.BLOCK_NIGHTS') }}
            </label>
            <StayGuests
              v-if="!block"
              v-model="guests"
              :listing="stay"
              :currency="calendar.currency"
            />
            <StayPicker
              :key="stay.id + '-' + revision"
              v-model="range"
              :initial-date="date < calendar.today ? calendar.today : date"
              :today="calendar.today"
              :listing="stay"
              :load="loadNights"
            />
          </template>
          <QuoteSummary
            v-if="!block && (!stay || ready)"
            :quote="quote"
            :show-items="!!stay"
          />
          <TimePicker
            v-if="!stay"
            :key="provider + '-' + revision"
            v-model="start"
            :initial-date="date < calendar.today ? calendar.today : date"
            :calendar="calendar"
            :service-ids="selected"
            :load="load"
          />
        </template>
      </div>
      <template v-else>
        <label>
          {{ t('AGENDA.SUBJECT') }}
          <input v-model.trim="title" type="text" maxlength="160" required />
        </label>
        <div class="grid grid-cols-[minmax(0,1fr)_96px] gap-3">
          <label>
            {{ t('AGENDA.START') }}
            <input v-model="dateTime" type="datetime-local" required />
          </label>
          <label>
            {{ t('AGENDA.DURATION') }}
            <input
              v-model.number="minutes"
              type="number"
              min="1"
              max="1440"
              required
            />
          </label>
        </div>
      </template>
      <div v-if="kind !== 'event' && !block" class="mb-3">
        <div v-if="contact" class="flex items-center justify-between">
          {{ contact.name }}
          <Button
            type="button"
            ghost
            :label="t('AGENDA.CHANGE')"
            @click="contact = null"
          />
        </div>
        <template v-else>
          <label>
            {{ t('AGENDA.CONTACT') }}
            <input
              v-model.trim="query"
              type="search"
              :placeholder="t('AGENDA.SEARCH')"
              autocomplete="off"
            />
          </label>
          <div
            v-if="query && !searching"
            class="max-h-36 overflow-auto rounded-lg border border-n-weak p-1"
          >
            <p v-if="!contacts.length" role="status">
              {{ t('AGENDA.NO_MATCH') }}
            </p>
            <button
              v-for="item in contacts"
              :key="item.id"
              type="button"
              class="block w-full py-2 text-start hover:bg-n-alpha-2"
              @click="
                contact = item;
                query = '';
              "
            >
              {{ t('AGENDA.CONTACT_RESULT', item) }}
            </button>
          </div>
        </template>
      </div>
      <label v-if="!stay">
        {{ t('AGENDA.LOCATION') }}
        <input
          v-model.trim="location"
          type="text"
          list="channels"
          :required="kind === 'meeting'"
          maxlength="255"
          :placeholder="t('AGENDA.LOCATION_HINT')"
        />
      </label>
      <datalist id="channels">
        <option :value="t('AGENDA.WHATSAPP')" />
        <option :value="t('AGENDA.IN_PERSON')" />
      </datalist>
      <p v-if="error" class="text-n-ruby-11" role="alert">{{ error }}</p>
      <div class="flex justify-end gap-2">
        <Button
          slate
          ghost
          type="button"
          :label="t('AGENDA.CANCEL')"
          @click="emit('close')"
        />
        <Button
          type="submit"
          :disabled="
            saving ||
            (appointment && (stay ? !ready : !start)) ||
            (kind === 'meeting' && !contact)
          "
          :label="t('AGENDA.SAVE')"
        />
      </div>
    </form>
  </dialog>
</template>
