<script setup>
import { onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Dialog from 'next/dialog/Dialog.vue';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';

const { t, locale } = useI18n();
const state = ref(null);
const busy = ref(false);
const confirmation = ref(null);
const pending = ref(null);
const error = ref('');
const local =
  window.location.protocol !== 'https:' ||
  ['localhost', '127.0.0.1'].includes(window.location.hostname);
let disposed = false;
onUnmounted(() => {
  disposed = true;
});
async function load() {
  const { data } = await api.read('subscription');
  state.value = data;
}
async function run(task) {
  if (busy.value || disposed) return;
  error.value = '';
  busy.value = true;
  try {
    await task();
  } catch {
    error.value = t('AGENDA.SYNC_ERROR');
  } finally {
    busy.value = false;
  }
}
onMounted(() => run(load));
function requestChange(action, title) {
  pending.value = { action, title };
  confirmation.value.open();
}
function change(action) {
  run(async () => {
    if (action === 'disconnect')
      await api.save('subscription/disconnect', {}, 'delete');
    else await api.save('subscription', {}, action);
    if (!disposed) await load();
  });
}
function confirmChange() {
  confirmation.value.close();
  change(pending.value.action);
}
function copy() {
  run(async () => {
    const { data } = await api.save('subscription/link', {});
    if (disposed) return;
    await navigator.clipboard.writeText(data.url);
    useAlert(t('AGENDA.SYNC_COPIED'));
  });
}
function googleLibrary() {
  if (window.google?.accounts?.oauth2) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'https://accounts.google.com/gsi/client';
    script.onload = resolve;
    script.onerror = reject;
    document.head.appendChild(script);
  });
}
function connect() {
  run(async () => {
    await googleLibrary();
    if (disposed) return;
    const code = await new Promise((resolve, reject) => {
      const client = window.google.accounts.oauth2.initCodeClient({
        client_id: state.value.google_client_id,
        scope: 'https://www.googleapis.com/auth/calendar.app.created',
        include_granted_scopes: false,
        ux_mode: 'popup',
        callback: result => (result.code ? resolve(result.code) : reject()),
        error_callback: reject,
      });
      client.requestCode();
    });
    if (disposed) return;
    const { data } = await api.save(
      'subscription/google',
      { authorization_code: code },
      'post',
      { 'X-Requested-With': 'XMLHttpRequest' }
    );
    state.value = data;
  });
}
</script>

<template>
  <SettingsLayout
    :is-loading="!state && !error"
    :loading-message="t('AGENDA.LOADING_SETTINGS')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('AGENDA.SYNC_TITLE')"
        :description="t('AGENDA.SYNC_INTRO')"
      />
    </template>
    <template #body>
      <div class="max-w-3xl space-y-6 text-body-main text-n-slate-11">
        <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
        <template v-if="state">
          <p class="rounded-xl bg-n-alpha-1 p-4">
            {{ t('AGENDA.SYNC_PRIVACY') }}
          </p>
          <section class="space-y-3">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <h2 class="m-0 text-heading-2 text-n-slate-12">
                {{ t('AGENDA.SYNC_APPLE') }}
              </h2>
              <div
                role="status"
                :class="state.enabled ? 'text-n-teal-11' : 'text-n-slate-11'"
              >
                {{ state.enabled ? t('AGENDA.SYNC_ON') : t('AGENDA.SYNC_OFF') }}
              </div>
            </div>
            <p>{{ t('AGENDA.SYNC_APPLE_SETUP') }}</p>
            <p v-if="local" class="text-n-amber-11">
              {{ t('AGENDA.SYNC_REACHABLE') }}
            </p>
            <p>{{ t('AGENDA.SYNC_SAFETY') }}</p>
            <div class="flex flex-wrap gap-2">
              <Button
                v-if="!state.enabled"
                :disabled="busy"
                :label="t('AGENDA.SYNC_ENABLE')"
                @click="change('put')"
              />
              <template v-else>
                <Button
                  icon="i-lucide-copy"
                  :disabled="busy"
                  :label="t('AGENDA.SYNC_COPY')"
                  @click="copy"
                />
                <Button
                  faded
                  slate
                  :disabled="busy"
                  :label="t('AGENDA.SYNC_ROTATE')"
                  @click="requestChange('put', t('AGENDA.SYNC_ROTATE'))"
                />
                <Button
                  faded
                  ruby
                  :disabled="busy"
                  :label="t('AGENDA.SYNC_REVOKE')"
                  @click="requestChange('delete', t('AGENDA.SYNC_REVOKE'))"
                />
              </template>
            </div>
          </section>
          <section class="space-y-3 border-t border-n-weak pt-6">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <h2 class="m-0 text-heading-2 text-n-slate-12">
                {{ t('AGENDA.SYNC_GOOGLE') }}
              </h2>
              <span role="status">{{
                state.google_connected
                  ? t('AGENDA.SYNC_CONNECTED')
                  : t('AGENDA.SYNC_DISCONNECTED')
              }}</span>
            </div>
            <p>{{ t('AGENDA.SYNC_GOOGLE_HELP') }}</p>
            <template v-if="state.google_connected">
              <p v-if="state.google_error" role="alert" class="text-n-ruby-11">
                {{ t('AGENDA.SYNC_FAILED') }}
              </p>
              <p>
                {{
                  state.google_synced_at
                    ? t('AGENDA.SYNC_LAST', {
                        time: new Date(state.google_synced_at).toLocaleString(
                          locale.replace('_', '-')
                        ),
                      })
                    : t('AGENDA.SYNC_PENDING')
                }}
              </p>
              <p>{{ t('AGENDA.SYNC_CLEANUP') }}</p>
              <Button
                faded
                ruby
                :disabled="busy"
                :label="t('AGENDA.SYNC_DISCONNECT')"
                @click="
                  requestChange('disconnect', t('AGENDA.SYNC_DISCONNECT'))
                "
              />
            </template>
            <Button
              v-else-if="state.google_client_id"
              :disabled="busy"
              :label="t('AGENDA.SYNC_CONNECT')"
              @click="connect"
            />
            <p v-else>{{ t('AGENDA.SYNC_UNCONFIGURED') }}</p>
          </section>
          <Dialog
            ref="confirmation"
            type="alert"
            :title="pending?.title"
            :confirm-button-label="pending?.title"
            :description="
              pending?.action === 'disconnect'
                ? t('AGENDA.SYNC_DISCONNECT_CONFIRM')
                : t('AGENDA.SYNC_CONFIRM')
            "
            @confirm="confirmChange"
          />
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
