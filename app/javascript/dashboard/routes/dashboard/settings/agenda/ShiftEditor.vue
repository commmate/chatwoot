<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import { agendaDates, plusDays } from 'shared/agenda/format';
const props = defineProps({ busy: Boolean, unrestricted: Boolean });
const shifts = defineModel({ type: Array, required: true });
const { t, locale } = useI18n();
const { displayDay } = agendaDates(locale);
const weekdayName = day =>
  displayDay(plusDays('2026-01-04', day), { weekday: 'long' });
const ranges = day => shifts.value.filter(item => item.weekday === day);
function add(day) {
  const first = !ranges(day).length;
  shifts.value.push({
    weekday: day,
    opens_at: first ? '09:00' : '',
    closes_at: first ? '17:00' : '',
  });
}
const invalid = computed(
  () =>
    !props.unrestricted &&
    shifts.value.some(row => {
      const list = ranges(row.weekday);
      const previous = list[list.indexOf(row) - 1];
      return (
        !row.opens_at ||
        !row.closes_at ||
        row.opens_at >= row.closes_at ||
        previous?.closes_at >= row.opens_at
      );
    })
);
</script>

<template>
  <fieldset class="min-w-0" :disabled="busy">
    <template v-if="!unrestricted">
      <fieldset
        v-for="day in [1, 2, 3, 4, 5, 6, 0]"
        :key="day"
        class="mb-2 flex flex-wrap items-center gap-3 rounded-xl border border-n-weak bg-n-solid-1 p-3"
      >
        <span class="w-full sm:w-28 font-medium">
          {{ weekdayName(day) }}
        </span>
        <div class="flex w-full min-w-0 lg:w-auto lg:flex-1 flex-col gap-2">
          <span v-if="!ranges(day).length" class="text-n-slate-11">
            {{ t('AGENDA.CLOSED') }}
          </span>
          <div
            v-for="(shift, index) in ranges(day)"
            :key="index"
            class="flex items-center gap-1"
          >
            <input
              v-model="shift.opens_at"
              type="time"
              :aria-label="weekdayName(day) + ' ' + t('AGENDA.START')"
              class="!mb-0 !w-28 min-w-0"
              required
            />
            <input
              v-model="shift.closes_at"
              type="time"
              :aria-label="weekdayName(day) + ' ' + t('AGENDA.END')"
              class="!mb-0 !w-28 min-w-0"
              required
            />
            <Button
              slate
              ghost
              icon="i-lucide-x"
              type="button"
              :aria-label="t('AGENDA.REMOVE')"
              @click="shifts.splice(shifts.indexOf(shift), 1)"
            />
          </div>
        </div>
        <Button
          slate
          ghost
          icon="i-lucide-plus"
          type="button"
          :label="t('AGENDA.ADD_HOURS')"
          @click="add(day)"
        />
        <Button
          v-if="ranges(day).length"
          slate
          ghost
          type="button"
          :label="t('AGENDA.DAY_OFF')"
          @click="shifts = shifts.filter(item => item.weekday !== day)"
        />
      </fieldset>
    </template>
    <p v-if="invalid" role="alert" class="mb-3 text-sm text-n-ruby-11">
      {{ t('AGENDA.INVALID_HOURS') }}
    </p>
    <Button
      type="submit"
      :disabled="busy || invalid"
      :label="t('AGENDA.SAVE')"
    />
  </fieldset>
</template>
