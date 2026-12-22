<script setup>
import { computed, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import { errorMessage } from 'shared/agenda/format';
const { t } = useI18n();
const options = ref(null);
const form = ref({});
const error = ref('');
const busy = ref(false);
const templates = computed(
  () =>
    options.value?.inboxes.find(item => item.id === form.value.inbox_id)
      ?.templates || []
);
const stages = ['receipt', 'confirmation'];
async function load() {
  try {
    const { data } = await api.read('stay_messaging');
    options.value = data;
    form.value = {
      inbox_id: '',
      label_id: '',
      receipt: '',
      confirmation: '',
      ...data.settings,
    };
  } catch (e) {
    error.value = errorMessage(e, t);
  }
}
onMounted(load);
async function save(enabled) {
  busy.value = true;
  error.value = '';
  try {
    await api.save('stay_messaging', { ...form.value, enabled }, 'put');
    await load();
    useAlert(t('AGENDA.SAVED'));
  } catch (e) {
    error.value = errorMessage(e, t);
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <form class="max-w-2xl space-y-4" @submit.prevent="save(true)">
    <h2 class="text-heading-2">{{ t('AGENDA.STAY_MESSAGES') }}</h2>
    <p class="text-n-slate-11">{{ t('AGENDA.MESSAGING_HELP') }}</p>
    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    <template v-if="options">
      <p v-if="options.restricted" class="text-n-amber-11">
        {{ t('AGENDA.RESTRICTED_SENDER') }}
      </p>
      <p
        v-else-if="!options.settings.inbox_id"
        class="rounded-lg bg-n-amber-3 p-3 text-n-amber-11"
      >
        {{ t('AGENDA.MANUAL_STATUS') }}
      </p>
      <p v-else class="text-n-teal-11">{{ t('AGENDA.AUTO_STATUS') }}</p>
      <fieldset :disabled="busy" class="min-w-0 space-y-3">
        <label for="stay-sender">{{ t('AGENDA.WA_SENDER') }}</label>
        <select
          id="stay-sender"
          v-model="form.inbox_id"
          required
          @change="
            form.receipt = '';
            form.confirmation = '';
          "
        >
          <option disabled value="">{{ t('AGENDA.SELECT_SENDER') }}</option>
          <option
            v-for="item in options.inboxes"
            :key="item.id"
            :value="item.id"
          >
            {{ item.name }}
          </option>
        </select>
        <label for="stay-label">{{ t('AGENDA.WA_LABEL') }}</label>
        <select id="stay-label" v-model="form.label_id" required>
          <option disabled value="">{{ t('AGENDA.SELECT_LABEL') }}</option>
          <option
            v-for="item in options.labels"
            :key="item.id"
            :value="item.id"
          >
            {{ item.title }}
          </option>
        </select>
        <p class="text-sm text-n-slate-11">{{ t('AGENDA.TEMPLATE_HELP') }}</p>
        <div
          v-for="stage in stages"
          :key="stage"
          class="rounded-lg border border-n-weak p-4"
        >
          <label :for="'template-' + stage">{{
            stage === 'receipt'
              ? t('AGENDA.NOTICE_RECEIPT')
              : t('AGENDA.NOTICE_CONFIRMATION')
          }}</label>
          <select :id="'template-' + stage" v-model="form[stage]">
            <option value="">{{ t('AGENDA.MANUAL_TEMPLATE') }}</option>
            <option
              v-for="item in templates"
              :key="item.key"
              :value="item.key"
              :disabled="
                item.key ===
                form[stage === 'receipt' ? 'confirmation' : 'receipt']
              "
            >
              {{ [item.params.name, item.params.language].join(' · ') }}
            </option>
          </select>
          <p class="text-sm text-n-slate-11">
            {{
              templates.find(item => item.key === form[stage])?.text ||
              (stage === 'receipt'
                ? t('AGENDA.SAMPLE_RECEIPT')
                : t('AGENDA.SAMPLE_CONFIRMATION'))
            }}
          </p>
        </div>
        <Button
          type="submit"
          :disabled="!form.inbox_id || !form.label_id || busy"
          :label="t('AGENDA.SAVE')"
        />
        <Button
          v-if="options.settings.inbox_id || options.restricted"
          type="button"
          slate
          ghost
          :label="t('AGENDA.DISABLE_MESSAGES')"
          @click="save(false)"
        />
      </fieldset>
    </template>
  </form>
</template>
