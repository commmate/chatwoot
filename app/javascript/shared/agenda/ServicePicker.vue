<script setup>
import { computed, watch } from 'vue';
import { money, displayDuration } from './format';
import { startingRate } from './stayPricing';
import StayCapacity from './StayCapacity.vue';

const props = defineProps({
  services: { type: Array, required: true },
  currency: { type: String, required: true },
});
const selected = defineModel({ type: Array, required: true });
const stays = computed(() => props.services.filter(service => service.stay));
const appointments = computed(() =>
  props.services.filter(service => !service.stay)
);
const lodging = defineModel('lodging', { type: Boolean, default: false });
watch(
  stays,
  listings => {
    lodging.value =
      listings.length > 0 &&
      (!appointments.value.length ||
        listings.some(item => selected.value.includes(item.id)));
  },
  { immediate: true }
);
function mode(value) {
  if (lodging.value === value) return;
  lodging.value = value;
  selected.value = [];
}
</script>

<template>
  <fieldset class="grid gap-2">
    <legend class="mb-1 text-base font-semibold">
      {{
        lodging && stays.length ? $t('AGENDA.STAY_TITLE') : $t('AGENDA.CHOOSE')
      }}
    </legend>
    <div
      v-if="stays.length && appointments.length"
      class="mb-2 grid grid-cols-2 gap-1 rounded-xl bg-n-alpha-2 p-1"
    >
      <button
        v-for="value in [false, true]"
        :key="String(value)"
        type="button"
        class="flex items-center justify-center gap-2 rounded-lg px-2 py-2 font-medium"
        :aria-pressed="lodging === value"
        :class="
          lodging === value
            ? 'bg-n-solid-1 text-n-brand shadow-sm'
            : 'text-n-slate-11'
        "
        @click="mode(value)"
      >
        <span
          class="size-4"
          :class="value ? 'i-lucide-bed-double' : 'i-lucide-calendar-days'"
        />
        {{ value ? $t('AGENDA.STAY') : $t('AGENDA.APPOINTMENT') }}
      </button>
    </div>
    <template v-if="lodging && stays.length">
      <p v-if="stays.length > 1 || !selected.length" class="text-n-slate-11">
        {{ $t('AGENDA.CHOOSE_STAY') }}
      </p>
      <label
        v-for="item in stays"
        :key="item.id"
        class="flex cursor-pointer items-center gap-3 rounded-xl border p-3"
        :class="
          selected.includes(item.id)
            ? 'border-n-brand bg-n-teal-2'
            : 'border-n-weak'
        "
      >
        <input
          type="radio"
          name="property"
          :checked="selected.includes(item.id)"
          class="size-4 shrink-0 accent-n-brand"
          @change="selected = [item.id]"
        />
        <span class="flex-1 break-words font-medium">
          {{ item.name }}
          <StayCapacity v-if="item.max_guests" :max-guests="item.max_guests" />
          <span class="block text-xs font-normal text-n-slate-11">{{
            $t('AGENDA.STAY_HOURS', item)
          }}</span>
        </span>
        <span v-if="startingRate(item) !== null" class="text-end tabular-nums">
          <span
            v-if="['extra', 'tiered'].includes(item.pricing_mode)"
            class="block text-xs text-n-slate-11"
          >
            {{ $t('AGENDA.FROM_RATE') }}
          </span>
          {{
            startingRate(item)
              ? money(startingRate(item), currency)
              : $t('AGENDA.FREE')
          }}
          <span v-if="startingRate(item)" class="block text-xs text-n-slate-11">
            {{ $t('AGENDA.PER_NIGHT') }}
          </span>
        </span>
      </label>
    </template>
    <template v-else>
      <p class="text-n-slate-11">
        {{
          services.length ? $t('AGENDA.SELECT_HINT') : $t('AGENDA.NO_SERVICES')
        }}
      </p>
      <label
        v-for="service in appointments"
        :key="service.id"
        class="flex cursor-pointer items-center gap-3 rounded-xl border px-3.5 py-3"
        :class="
          selected.includes(service.id)
            ? 'border-n-brand bg-n-teal-2'
            : 'border-n-weak hover:bg-n-slate-2'
        "
      >
        <input
          v-model="selected"
          type="checkbox"
          :disabled="selected.length >= 20 && !selected.includes(service.id)"
          class="size-4 accent-n-brand"
          :value="service.id"
        />
        <span class="flex-1 break-words leading-5">
          {{ service.name }}
          <span class="block text-xs font-normal text-n-slate-11">
            {{ displayDuration(service.duration, $i18n.locale) }}
          </span>
        </span>
        <span v-if="service.price_cents !== null" class="tabular-nums">
          {{
            service.price_cents
              ? money(service.price_cents, currency)
              : $t('AGENDA.FREE')
          }}
        </span>
      </label>
    </template>
  </fieldset>
</template>
