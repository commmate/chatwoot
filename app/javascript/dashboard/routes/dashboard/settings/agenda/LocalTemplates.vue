<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';

const { accountId, accountScopedRoute } = useAccount();
const { t } = useI18n();
const records = ref([]);
const labels = ref([]);
const query = ref('');
const form = ref(null);
const deleting = ref(false);
const loading = ref(false);
const busy = ref(false);
const error = ref('');
const filtered = computed(() =>
  records.value.filter(item =>
    [item.name, item.body].some(value =>
      value.toLowerCase().includes(query.value.trim().toLowerCase())
    )
  )
);
const review = computed(() => form.value?.purpose === 'review');
const purposeLabel = value =>
  t(value === 'review' ? 'AGENDA.LOCAL_REVIEW' : 'AGENDA.LOCAL_CONFIRMATION');

function edit(item = null) {
  form.value = item
    ? { ...item }
    : {
        name: '',
        purpose: 'confirmation',
        body: '',
        review_url: '',
        label_id: null,
      };
  error.value = '';
  deleting.value = false;
}

async function load() {
  const id = accountId.value;
  loading.value = true;
  error.value = '';
  try {
    const { data } = await api.read('message_templates');
    if (id !== accountId.value) return;
    records.value = data.templates;
    labels.value = data.labels;
  } catch {
    if (id === accountId.value) error.value = t('AGENDA.LOCAL_LOAD_ERROR');
  } finally {
    if (id === accountId.value) loading.value = false;
  }
}
watch(
  accountId,
  () => {
    records.value = [];
    labels.value = [];
    form.value = null;
    query.value = '';
    load();
  },
  { immediate: true }
);

async function save(remove = false) {
  if (busy.value) return;
  const id = accountId.value;
  const value = { ...form.value };
  if (!review.value) Object.assign(value, { review_url: null, label_id: null });
  const path = 'message_templates' + (value.id ? '/' + value.id : '');
  busy.value = true;
  error.value = '';
  try {
    const method = value.id ? 'patch' : 'post';
    await api.save(
      path,
      remove ? { lock_version: value.lock_version } : value,
      remove ? 'delete' : method
    );
    if (id !== accountId.value) return;
    form.value = null;
    query.value = '';
    useAlert(t(remove ? 'AGENDA.LOCAL_DELETED' : 'AGENDA.SAVED'));
    await load();
  } catch (e) {
    if (id === accountId.value)
      error.value = t(
        e.response?.status === 409
          ? 'AGENDA.LOCAL_CONFLICT'
          : 'AGENDA.LOCAL_SAVE_ERROR'
      );
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <SettingsLayout
    :is-loading="loading"
    :loading-message="t('AGENDA.LOCAL_LOADING')"
  >
    <template #header>
      <router-link
        :to="accountScopedRoute('automation_list')"
        class="inline-flex items-center gap-1 text-sm text-n-slate-11 hover:text-n-brand"
      >
        <span class="i-lucide-arrow-left size-4" />{{ t('AUTOMATION.HEADER') }}
      </router-link>
      <BaseSettingsHeader
        v-model:search-query="query"
        :title="t('AGENDA.LOCAL_TITLE')"
        :description="t('AGENDA.LOCAL_DESCRIPTION')"
        :search-placeholder="form ? '' : t('AGENDA.LOCAL_SEARCH')"
      >
        <template v-if="!form" #actions>
          <Button
            sm
            icon="i-lucide-plus"
            :label="t('AGENDA.LOCAL_NEW')"
            @click="edit()"
          />
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <p v-if="error" role="alert" class="mb-3 text-sm text-n-ruby-11">
        {{ error }}
      </p>
      <form
        v-if="form"
        class="grid grid-cols-1 gap-6 lg:grid-cols-2"
        @submit.prevent="save()"
      >
        <fieldset :disabled="busy" class="min-w-0 space-y-4 text-sm">
          <label class="block">
            {{ t('AGENDA.LOCAL_NAME') }}
            <input
              v-model.trim="form.name"
              type="text"
              class="w-full"
              required
              maxlength="100"
            />
          </label>
          <label class="block">
            {{ t('AGENDA.LOCAL_USE') }}
            <select v-model="form.purpose">
              <option value="confirmation">
                {{ purposeLabel('confirmation') }}
              </option>
              <option value="review">{{ purposeLabel('review') }}</option>
            </select>
          </label>
          <label class="block">
            {{ t('AGENDA.LOCAL_BODY') }}
            <textarea
              v-model="form.body"
              rows="5"
              required
              maxlength="1500"
              :placeholder="
                t(
                  review
                    ? 'AGENDA.LOCAL_REVIEW_SAMPLE'
                    : 'AGENDA.LOCAL_CONFIRM_SAMPLE'
                )
              "
            />
          </label>
          <template v-if="review">
            <label class="block">
              {{ t('AGENDA.LOCAL_URL') }}
              <input
                v-model.trim="form.review_url"
                type="url"
                pattern="https://.+"
                required
                maxlength="2048"
                dir="ltr"
              />
            </label>
            <label class="block">
              {{ t('AGENDA.SUBSCRIPTION') }}
              <select v-model="form.label_id" required>
                <option disabled :value="null">
                  {{ t('AGENDA.CHOOSE_SUBSCRIPTION') }}
                </option>
                <option v-for="item in labels" :key="item.id" :value="item.id">
                  {{ item.title }}
                </option>
              </select>
            </label>
            <p v-if="!labels.length" class="text-n-amber-11">
              {{ t('AGENDA.LOCAL_LABEL_HINT') }}
            </p>
          </template>
          <div v-if="deleting" class="flex flex-wrap items-center gap-2">
            <p class="w-full">{{ t('AGENDA.LOCAL_DELETE_HINT') }}</p>
            <Button
              type="button"
              ruby
              :label="t('AGENDA.DELETE')"
              @click="save(true)"
            />
            <Button
              type="button"
              slate
              ghost
              :label="t('AGENDA.CANCEL')"
              @click="deleting = false"
            />
          </div>
          <div v-else class="flex flex-wrap gap-2">
            <Button
              type="submit"
              :disabled="
                !form.name ||
                !form.body.trim() ||
                (review && !labels.some(l => l.id === form.label_id))
              "
              :label="t('AGENDA.SAVE')"
            />
            <Button
              type="button"
              slate
              ghost
              :label="t('AGENDA.CANCEL')"
              @click="
                form = null;
                error = '';
              "
            />
            <Button
              v-if="form.id"
              type="button"
              ruby
              ghost
              icon="i-lucide-trash"
              class="ms-auto"
              :label="t('AGENDA.DELETE')"
              @click="deleting = true"
            />
          </div>
        </fieldset>
        <aside
          class="min-w-0 p-5 space-y-3 border rounded-xl bg-n-alpha-1 border-n-weak self-start"
        >
          <h3 class="text-heading-3 text-n-slate-12">
            {{ t('AGENDA.LOCAL_PREVIEW') }}
          </h3>
          <div
            class="p-4 text-sm rounded-xl bg-n-solid-2 shadow-sm text-n-slate-12"
          >
            <p class="whitespace-pre-wrap break-words">
              {{
                form.body ||
                t(
                  review
                    ? 'AGENDA.LOCAL_REVIEW_SAMPLE'
                    : 'AGENDA.LOCAL_CONFIRM_SAMPLE'
                )
              }}
            </p>
            <div class="flex items-start gap-2 mt-3 text-n-brand">
              <span class="i-lucide-link size-4 shrink-0" />
              <span class="break-all">{{
                review
                  ? form.review_url || t('AGENDA.LOCAL_URL')
                  : t('AGENDA.LOCAL_PRIVATE')
              }}</span>
            </div>
          </div>
          <p class="text-sm text-n-slate-11">
            {{ t(review ? 'AGENDA.LOCAL_MANUAL' : 'AGENDA.LOCAL_AUTO') }}
          </p>
        </aside>
      </form>
      <div v-else class="divide-y divide-n-weak">
        <p
          v-if="!filtered.length && !error"
          class="py-12 text-center text-n-slate-11"
        >
          {{ t('AGENDA.LOCAL_EMPTY') }}
        </p>
        <button
          v-for="item in filtered"
          :key="item.id"
          type="button"
          class="flex items-center w-full gap-3 py-4 text-start hover:bg-n-alpha-1"
          @click="edit(item)"
        >
          <span
            class="grid rounded-xl border border-n-weak size-10 shrink-0 place-items-center"
          >
            <span
              class="size-5 text-n-slate-11"
              :class="
                item.purpose === 'review'
                  ? 'i-lucide-star'
                  : 'i-lucide-calendar-check'
              "
            />
          </span>
          <span class="flex flex-col min-w-0 gap-1">
            <strong class="truncate text-heading-3 text-n-slate-12">{{
              item.name
            }}</strong>
            <span class="text-xs text-n-slate-11">{{
              purposeLabel(item.purpose)
            }}</span>
            <span class="truncate text-sm text-n-slate-11">{{
              item.body
            }}</span>
          </span>
          <span
            class="ms-auto i-lucide-pencil size-4 shrink-0 text-n-slate-11"
          />
        </button>
      </div>
    </template>
  </SettingsLayout>
</template>
