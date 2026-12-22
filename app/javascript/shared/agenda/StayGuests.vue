<script setup>
import { computed } from 'vue';
import { money } from './format';
import { validGuests, nightlyRate } from './stayPricing';

const props = defineProps({
  listing: { type: Object, required: true },
  currency: { type: String, required: true },
});
const guests = defineModel({ type: [Number, String], required: true });
const rate = computed(() => nightlyRate(props.listing, guests.value));
const invalid = computed(
  () => guests.value !== '' && !validGuests(props.listing, guests.value)
);
</script>

<template>
  <div>
    <div class="flex items-center justify-between gap-3">
      <label class="flex min-w-0 flex-wrap items-center gap-2 font-medium">
        {{ $t('AGENDA.GUEST_COUNT') }}
        <input
          v-model.number="guests"
          class="no-margin block h-11 w-24 rounded-lg border border-n-weak bg-n-solid-1 px-3 py-2 text-base focus-visible:ring-2 focus-visible:ring-n-brand"
          name="guest_count"
          type="number"
          inputmode="numeric"
          min="1"
          :max="listing.max_guests"
          step="1"
          required
          :aria-invalid="invalid"
        />
      </label>
      <div
        aria-live="polite"
        class="shrink-0 text-end font-medium tabular-nums"
      >
        <template v-if="rate !== null">
          {{ rate ? money(rate, currency) : $t('AGENDA.FREE') }}
          <span v-if="rate" class="block text-xs text-n-slate-11">{{
            $t('AGENDA.PER_NIGHT')
          }}</span>
        </template>
      </div>
    </div>
    <p v-if="invalid" role="alert" class="mt-1 text-sm text-n-ruby-11">
      {{ $t('AGENDA.INVALID_PARTY', { max: listing.max_guests }) }}
    </p>
    <p
      v-if="listing.pricing_mode === 'extra'"
      class="mt-1 text-sm text-n-slate-11"
    >
      {{
        $t('AGENDA.EXTRA_HELP', {
          base: money(listing.price_cents, currency),
          included: $t('AGENDA.GUESTS', listing.included_guests),
          extra: money(listing.extra_guest_cents, currency),
        })
      }}
    </p>
    <p
      v-else-if="listing.pricing_mode === 'tiered'"
      class="mt-1 text-sm text-n-slate-11"
    >
      {{ $t('AGENDA.TIER_HELP') }}
    </p>
  </div>
</template>
