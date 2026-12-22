<script setup>
import { computed, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import PropertySource from './PropertySource.vue';

const props = defineProps({ calendar: { type: Object, required: true } });
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const properties = computed(() =>
  props.calendar.services.filter(item => item.stay)
);
const selected = computed(() =>
  properties.value.find(item => String(item.id) === route.query.property)
);
const status = ref(null);
const error = ref(false);
const loading = ref(false);
let request;
let timer;

function cleanup() {
  clearTimeout(timer);
  request?.abort();
}
async function load() {
  cleanup();
  if (!selected.value) return;
  error.value = false;
  loading.value = true;
  request = new AbortController();
  const { signal } = request;
  try {
    const { data } = await api.read(
      'properties/' + selected.value.id,
      {},
      signal
    );
    if (signal.aborted) return;
    status.value = data;
    if (data.sources.some(item => item.syncing)) timer = setTimeout(load, 2000);
  } catch {
    if (!signal.aborted) error.value = true;
  } finally {
    if (!signal.aborted) loading.value = false;
  }
}
watch(
  selected,
  () => {
    status.value = null;
    load();
  },
  { immediate: true }
);
onUnmounted(cleanup);
</script>

<template>
  <section class="space-y-4 text-body-main text-n-slate-12">
    <router-link
      :to="{ query: {} }"
      class="inline-flex items-center gap-2 text-n-brand"
    >
      <span class="i-lucide-arrow-left size-4" />{{ t('AGENDA.SERVICES') }}
    </router-link>
    <header class="flex flex-wrap items-center justify-between gap-2">
      <h2 class="m-0 text-heading-2">{{ t('AGENDA.UNIT_IMPORT') }}</h2>
      <label v-if="selected" class="min-w-0 max-w-full sm:w-72">
        {{ t('AGENDA.UNIT') }}
        <select
          :value="selected.id"
          class="no-margin"
          @change="
            router.replace({
              query: { property: $event.target.value },
            })
          "
        >
          <option v-for="unit in properties" :key="unit.id" :value="unit.id">
            {{ unit.name }}
          </option>
        </select>
      </label>
    </header>
    <p v-if="!selected">{{ t('AGENDA.ADD_UNIT') }}</p>
    <div v-else-if="error" role="alert">
      {{ t('AGENDA.SYNC_ERROR') }}
      <Button ghost :label="t('AGENDA.REFRESH')" @click="load" />
    </div>
    <template v-else-if="status">
      <div class="space-y-2 rounded-xl bg-n-alpha-1 p-4 text-n-slate-11">
        <p class="font-medium text-n-slate-12">
          {{ t('AGENDA.UNIT_DATES', { zone: calendar.time_zone }) }}
        </p>
        <p>{{ t('AGENDA.UNIT_PEERS') }}</p>
        <p
          v-if="status.demo"
          class="flex items-start gap-2 font-medium text-n-amber-11"
        >
          <span class="i-lucide-flask-conical size-4 shrink-0" />
          {{ t('AGENDA.UNIT_SAMPLE') }}
        </p>
        <p v-else-if="!status.encryption" role="alert" class="text-n-ruby-11">
          {{ t('AGENDA.UNIT_ENCRYPT') }}
        </p>
      </div>
      <div class="grid items-start gap-4 xl:grid-cols-2">
        <PropertySource
          v-for="item in status.sources"
          :key="selected.id + item.provider"
          :item="item"
          :service-id="selected.id"
          :demo="status.demo"
          :encryption="status.encryption"
          :zone="calendar.time_zone"
          @changed="load"
        />
      </div>
      <p class="text-sm text-n-slate-11">{{ t('AGENDA.UNIT_PRIVACY') }}</p>
    </template>
    <p v-else-if="loading" role="status">{{ t('AGENDA.LOADING_SETTINGS') }}</p>
  </section>
</template>
