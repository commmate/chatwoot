<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import { agendaDates } from 'shared/agenda/format';

const props = defineProps({
  item: { type: Object, required: true },
  serviceId: { type: Number, required: true },
  demo: Boolean,
  encryption: Boolean,
  zone: { type: String, required: true },
});
const emit = defineEmits(['changed']);
const { t, locale } = useI18n();
const { displayDay } = agendaDates(locale);
const airbnb = computed(() => props.item.provider === 'airbnb');
const name = computed(() =>
  airbnb.value ? t('AGENDA.AIRBNB') : t('AGENDA.BOOKING_COM')
);
const busy = ref(false);
const error = ref('');
const secret = ref('');
const removing = ref(false);
const editing = ref(false);
const state = computed(() => {
  if (props.item.syncing) return t('AGENDA.UNIT_UPDATING');
  if (!props.item.configured) return t('AGENDA.UNIT_OFF');
  if (props.item.failure) return t('AGENDA.UNIT_FAILED');
  return props.item.sample ? t('AGENDA.UNIT_SIMULATED') : t('AGENDA.UNIT_ON');
});
const updated = computed(() =>
  new Date(props.item.last_success_at).toLocaleString(
    locale.value.replace('_', '-'),
    {
      timeZone: props.zone,
      dateStyle: 'medium',
      timeStyle: 'short',
    }
  )
);
const rangeText = range => range.map(day => displayDay(day)).join(' – ');
async function send(action, method, body = {}) {
  if (busy.value) return;
  busy.value = true;
  error.value = '';
  removing.value = false;
  try {
    await api.save(
      ['properties', props.serviceId, props.item.provider, action].join('/'),
      body,
      method
    );
    editing.value = false;
    emit('changed');
  } catch (e) {
    error.value =
      e.response?.status === 422
        ? t('AGENDA.UNIT_BAD_URL')
        : t('AGENDA.SYNC_ERROR');
  } finally {
    secret.value = '';
    busy.value = false;
  }
}
function connect() {
  send(
    'import',
    'put',
    props.demo ? { sample: true } : { source_url: secret.value }
  );
}
</script>

<template>
  <article
    class="min-w-0 space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-4"
  >
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h3 class="m-0 text-base font-semibold">{{ name }}</h3>
      <div
        role="status"
        class="rounded-lg px-2 py-1 text-xs font-medium"
        :class="
          item.failure
            ? 'bg-n-ruby-3 text-n-ruby-11'
            : item.configured
              ? 'bg-n-teal-3 text-n-teal-11'
              : 'bg-n-alpha-2'
        "
      >
        {{ state }}
      </div>
    </div>
    <p class="text-sm text-n-slate-11">
      {{ airbnb ? t('AGENDA.AIRBNB_GUIDE') : t('AGENDA.BOOKING_GUIDE') }}
    </p>
    <form class="space-y-2" @submit.prevent="connect">
      <label :for="'import-' + item.provider">{{
        t('AGENDA.UNIT_INPUT', { name })
      }}</label>
      <input
        :id="'import-' + item.provider"
        v-model.trim="secret"
        class="!mb-1"
        type="password"
        :disabled="busy || demo || !encryption || (item.configured && !editing)"
        :placeholder="
          item.configured && !editing
            ? '••••••••••••••••'
            : t('AGENDA.UNIT_PLACEHOLDER')
        "
        autocomplete="off"
        maxlength="2048"
        spellcheck="false"
        data-1p-ignore
        data-lpignore="true"
        required
      />
      <p v-if="error" role="alert" class="text-sm text-n-ruby-11">
        {{ error }}
      </p>
      <div v-if="!item.configured || editing" class="flex flex-wrap gap-2">
        <Button
          size="sm"
          type="submit"
          :disabled="busy || (!demo && (!encryption || !secret))"
          :label="demo ? t('AGENDA.UNIT_LOAD') : t('AGENDA.UNIT_CONNECT')"
        />
        <Button
          v-if="editing"
          size="sm"
          type="button"
          slate
          ghost
          :label="t('AGENDA.CANCEL')"
          @click="
            editing = false;
            secret = '';
            error = '';
          "
        />
      </div>
      <div v-else-if="removing" class="space-y-2">
        <p class="text-sm">{{ t('AGENDA.UNIT_REMOVE_HINT', { name }) }}</p>
        <Button
          size="sm"
          type="button"
          ruby
          :disabled="busy"
          :label="t('AGENDA.UNIT_REMOVE_CONFIRM')"
          @click="send('import', 'delete')"
        />
        <Button
          size="sm"
          type="button"
          slate
          ghost
          :label="t('AGENDA.CANCEL')"
          @click="removing = false"
        />
      </div>
      <div v-else class="flex flex-wrap gap-2">
        <Button
          size="sm"
          type="button"
          :disabled="busy || item.syncing"
          icon="i-lucide-refresh-cw"
          :label="t('AGENDA.UNIT_NOW')"
          @click="send('refresh', 'post')"
        />
        <Button
          size="sm"
          type="button"
          :disabled="busy || (!demo && !encryption)"
          slate
          ghost
          :label="t('AGENDA.UNIT_CHANGE')"
          @click="editing = true"
        />
        <Button
          size="sm"
          type="button"
          :disabled="busy"
          ruby
          ghost
          :label="t('AGENDA.UNIT_REMOVE')"
          @click="removing = true"
        />
      </div>
    </form>
    <section
      v-if="item.configured"
      class="space-y-2 border-t border-n-weak pt-3 text-sm"
    >
      <p class="text-n-slate-11">
        {{
          item.last_success_at
            ? t('AGENDA.UNIT_LAST', { date: updated })
            : t('AGENDA.UNIT_NEVER')
        }}
      </p>
      <p v-if="item.failure" role="alert" class="text-n-ruby-11">
        {{
          item.failure === 'fetch'
            ? t('AGENDA.UNIT_FETCH')
            : t('AGENDA.UNIT_INVALID')
        }}
        {{
          item.last_success_at
            ? t('AGENDA.UNIT_RETAINED')
            : t('AGENDA.UNIT_RETRY')
        }}
      </p>
      <div
        v-if="item.conflicts.length"
        class="rounded-lg bg-n-ruby-2 p-3 text-n-ruby-11"
        role="alert"
      >
        {{ t('AGENDA.UNIT_CONFLICT') }}
        <div v-for="range in item.conflicts" :key="range.join()">
          {{ rangeText(range) }}
        </div>
      </div>
      <div v-if="item.last_success_at">
        <strong class="font-medium">{{
          t('AGENDA.UNIT_RANGES', item.ranges.length)
        }}</strong>
        <ul class="max-h-40 list-none overflow-y-auto py-1 text-n-slate-11">
          <li v-for="range in item.ranges" :key="range.join()">
            {{ rangeText(range) }}
          </li>
        </ul>
      </div>
    </section>
  </article>
</template>
