<script setup>
import { computed, ref } from 'vue';
import { money } from 'shared/agenda/format';
import { nightlyRate } from 'shared/agenda/stayPricing';
import { ratesFor } from './stayRates';

defineProps({ currency: { type: String, required: true } });
const service = defineModel({ type: Object, required: true });
const capacity = computed(() =>
  Number.isInteger(service.value.max_guests) && service.value.max_guests > 0
    ? service.value.max_guests
    : 0
);
const limit = ref(12);
const extra = computed(() => service.value.pricing_mode === 'extra');
const tiered = computed(() => service.value.pricing_mode === 'tiered');
const example = computed(() => {
  if (!capacity.value || service.value.pricing_mode === 'flat') return null;
  const rates = ratesFor(service.value);
  return (
    rates &&
    nightlyRate({ ...rates, max_guests: capacity.value }, capacity.value)
  );
});
</script>

<template>
  <div>
    <div class="grid gap-x-3 sm:grid-cols-[1fr_2fr]">
      <label>
        {{ $t('AGENDA.MAX_GUESTS') }}
        <input
          :key="service.active || tiered || extra"
          v-model.number="service.max_guests"
          type="number"
          inputmode="numeric"
          min="1"
          max="2147483647"
          step="1"
          :required="service.active || tiered || extra"
          @invalid="
            $event.target.setCustomValidity($t('AGENDA.INVALID_CAPACITY'))
          "
          @input="$event.target.setCustomValidity('')"
        />
      </label>
      <label>
        {{ $t('AGENDA.STAY_PRICING') }}
        <select v-model="service.pricing_mode">
          <option value="flat">{{ $t('AGENDA.RATE_FLAT') }}</option>
          <option value="tiered">{{ $t('AGENDA.RATE_TIERED') }}</option>
          <option value="extra">{{ $t('AGENDA.RATE_EXTRA') }}</option>
        </select>
      </label>
    </div>
    <p
      v-if="!capacity && !tiered && !extra"
      class="mb-3 text-sm text-n-amber-11"
    >
      {{ $t('AGENDA.MISSING_CAPACITY') }}
    </p>
    <template v-if="tiered">
      <p class="mb-2 text-sm text-n-slate-11">
        {{ $t('AGENDA.TIER_HELP') }}
        {{ $t('AGENDA.COMPLETE_TIERS', { currency }) }}
      </p>
      <div class="grid grid-cols-2 gap-x-3 sm:grid-cols-4">
        <label v-for="size in Math.min(limit, capacity)" :key="size">
          {{ $t('AGENDA.GUESTS', size) }}
          <input
            v-model.trim="service.tiers[size - 1]"
            type="text"
            inputmode="decimal"
            pattern="[0-9]{1,8}([.,][0-9]{1,2})?"
            required
            @invalid="
              $event.target.setCustomValidity($t('AGENDA.INVALID_RATES'))
            "
            @input="$event.target.setCustomValidity('')"
          />
        </label>
      </div>
      <button
        v-if="capacity > limit"
        type="button"
        class="mb-3 text-n-brand"
        @click="limit += 12"
      >
        {{ $t('AGENDA.MORE_TIERS') }}
      </button>
    </template>
    <template v-else>
      <label>
        {{
          extra
            ? $t('AGENDA.BASE_RATE', { currency })
            : $t('AGENDA.NIGHT_RATE', { currency })
        }}
        <input
          :key="service.pricing_mode"
          v-model.trim="service.price"
          type="text"
          inputmode="decimal"
          pattern="[0-9]{1,8}([.,][0-9]{1,2})?"
          :required="extra"
          @invalid="$event.target.setCustomValidity($t('AGENDA.INVALID_RATES'))"
          @input="$event.target.setCustomValidity('')"
        />
      </label>
      <div v-if="extra" class="grid gap-x-3 sm:grid-cols-2">
        <label>
          {{ $t('AGENDA.INCLUDED_GUESTS') }}
          <input
            :key="capacity"
            v-model.number="service.included_guests"
            type="number"
            inputmode="numeric"
            min="1"
            :max="capacity"
            step="1"
            required
            @invalid="
              $event.target.setCustomValidity(
                $t('AGENDA.INVALID_PARTY', { max: capacity })
              )
            "
            @input="$event.target.setCustomValidity('')"
          />
        </label>
        <label>
          {{ $t('AGENDA.EXTRA_RATE', { currency }) }}
          <input
            v-model.trim="service.extraPrice"
            type="text"
            inputmode="decimal"
            pattern="[0-9]{1,8}([.,][0-9]{1,2})?"
            required
            @invalid="
              $event.target.setCustomValidity($t('AGENDA.INVALID_RATES'))
            "
            @input="$event.target.setCustomValidity('')"
          />
        </label>
      </div>
    </template>
    <p
      v-if="example !== null"
      class="mb-3 rounded-lg bg-n-teal-2 p-3 text-sm font-medium text-n-teal-11"
      aria-live="polite"
    >
      {{
        $t('AGENDA.RATE_EXAMPLE', {
          group: $t('AGENDA.GUESTS', capacity),
          rate: money(example, currency),
        })
      }}
    </p>
  </div>
</template>
