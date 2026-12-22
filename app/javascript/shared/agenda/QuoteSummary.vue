<script setup>
import { money, displayDuration } from './format';
import StayCapacity from './StayCapacity.vue';

defineProps({
  quote: { type: Object, required: true },
  showItems: { type: Boolean, default: false },
});
</script>

<template>
  <div class="space-y-2 text-sm tabular-nums" aria-live="polite">
    <template v-if="showItems">
      <div
        v-for="item in quote.items"
        :key="item.id"
        class="flex justify-between gap-3"
      >
        <span class="break-words">
          {{ item.name }}
          <StayCapacity v-if="item.max_guests" :max-guests="item.max_guests" />
        </span>
        <span v-if="!item.stay && item.price_cents !== null" class="shrink-0">
          {{
            item.price_cents
              ? money(item.price_cents, quote.currency)
              : $t('AGENDA.FREE')
          }}
        </span>
      </div>
    </template>
    <div
      v-if="quote.guest_count"
      class="flex flex-wrap justify-between gap-2 font-medium"
    >
      <span>{{ $t('AGENDA.GUESTS', quote.guest_count) }}</span>
      <span v-if="quote.nightly_cents !== null">
        {{
          quote.nightly_cents
            ? $t('AGENDA.NIGHT_CALC', {
                n: quote.nights,
                rate: money(quote.nightly_cents, quote.currency),
              })
            : $t('AGENDA.FREE')
        }}
      </span>
    </div>
    <p
      v-if="
        quote.guest_count > quote.items[0]?.included_guests &&
        quote.items[0]?.pricing_mode === 'extra'
      "
      class="text-xs text-n-slate-11"
    >
      {{
        $t('AGENDA.NIGHT_BREAKDOWN', {
          base: money(quote.items[0].price_cents, quote.currency),
          extra: money(quote.items[0].extra_guest_cents, quote.currency),
          count: quote.guest_count - quote.items[0].included_guests,
        })
      }}
    </p>
    <template v-if="quote.coupon">
      <div class="flex justify-between">
        <span>
          {{ $t('AGENDA.SUBTOTAL') }}
        </span>
        {{ money(quote.subtotal_cents, quote.currency) }}
      </div>
      <div class="flex justify-between text-n-teal-11">
        <span>
          {{ $t('AGENDA.DISCOUNT', { percent: quote.percentage }) }}
        </span>
        {{ money(-quote.discount_cents, quote.currency) }}
      </div>
    </template>
    <div
      class="flex justify-between gap-2 border-t border-n-weak pt-3 text-base font-semibold"
    >
      <span>
        {{
          quote.nights
            ? $t('AGENDA.STAY_TOTAL', {
                length: $t('AGENDA.NIGHTS', quote.nights),
              })
            : $t('AGENDA.TOTAL', {
                duration: displayDuration(quote.duration, $i18n.locale),
              })
        }}
      </span>
      <span v-if="quote.subtotal_cents">{{
        money(quote.total_cents, quote.currency)
      }}</span>
    </div>
  </div>
</template>
