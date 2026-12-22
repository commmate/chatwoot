<script setup>
import { ref, computed } from 'vue';
import DurationInput from 'next/input/DurationInput.vue';
import { DURATION_UNITS } from 'next/input/constants';
import { MIN_DELAY_MINUTES, MAX_DELAY_MINUTES } from '../automation/constants';

const props = defineProps({ reminder: Boolean, invalid: Boolean });
const delay = defineModel({ type: Number, default: null });
const { MINUTES, HOURS, DAYS } = DURATION_UNITS;
const unit = ref(delay.value % 60 === 0 ? HOURS : MINUTES);
if (delay.value % 1440 === 0 && (!props.reminder || delay.value > 1440))
  unit.value = DAYS;
const minimum = computed(() => {
  if (unit.value === DAYS) return 1440;
  return unit.value === HOURS ? 60 : MIN_DELAY_MINUTES;
});
</script>

<template>
  <div>
    <label>{{
      reminder ? $t('AGENDA.BEFORE_START') : $t('AGENDA.AFTER_END')
    }}</label>
    <div class="flex w-64 max-w-full gap-2">
      <DurationInput
        v-model="delay"
        v-model:unit="unit"
        :units="reminder ? [HOURS, DAYS] : undefined"
        :min="minimum"
        :max="MAX_DELAY_MINUTES"
      />
    </div>
    <p v-if="invalid" role="alert" class="text-xs text-n-ruby-11">
      {{ reminder ? $t('AGENDA.INVALID_REMINDER') : $t('AGENDA.DELAY_ERROR') }}
    </p>
  </div>
</template>
