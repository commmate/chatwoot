<script setup>
import { computed } from 'vue';
import { DonutChart } from '@chatwoot/viz';

const props = defineProps({
  data: { type: Object, required: true },
  ariaLabel: { type: String, required: true },
});

const hasData = computed(() =>
  props.data.segments.some(segment => segment.value > 0)
);
</script>

<template>
  <DonutChart
    v-if="hasData"
    :data="data"
    :aria-label="ariaLabel"
    :diameter="160"
    class="[--cw-viz-donut-label-color:rgb(var(--slate-11))] [--cw-viz-donut-tooltip-background:rgb(var(--solid-2))] [--cw-viz-donut-tooltip-color:rgb(var(--slate-12))]"
  />
  <p v-else class="grid h-full place-content-center text-sm text-n-slate-10">
    {{ $t('REPORT.NO_ENOUGH_DATA') }}
  </p>
</template>
