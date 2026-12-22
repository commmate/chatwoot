<script setup>
import { useAccount } from 'dashboard/composables/useAccount';
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { AVAILABLE_PERMISSIONS } from 'dashboard/constants/permissions';
import Button from 'next/button/Button.vue';
const props = defineProps({
  agent: { type: Object, required: true },
  readOnly: Boolean,
});
const emit = defineEmits(['saved']);
const { t } = useI18n();
const store = useStore();
const { isCloudFeatureEnabled } = useAccount();
const visiblePermissions = computed(() =>
  AVAILABLE_PERMISSIONS.filter(
    key =>
      isCloudFeatureEnabled('commmate_agenda') ||
      !['agenda_manage', 'settings_agenda_manage'].includes(key)
  )
);
const busy = ref(false);
const selected = ref([...props.agent.access_permissions]);
const dirty = computed(
  () =>
    selected.value.length !== props.agent.access_permissions.length ||
    selected.value.some(key => !props.agent.access_permissions.includes(key))
);
async function save() {
  if (
    props.readOnly ||
    busy.value ||
    props.agent.role !== 'agent' ||
    !dirty.value
  )
    return;
  busy.value = true;
  try {
    const payload = {
      id: props.agent.id,
      access_permissions: [...selected.value],
    };
    await store.dispatch('agents/update', payload);
    emit('saved', payload);
    useAlert(t('AGENT_MGMT.EDIT.API.SUCCESS_MESSAGE'));
  } catch {
    useAlert(t('AGENT_MGMT.EDIT.API.ERROR_MESSAGE'));
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <p
    v-if="agent.role === 'administrator'"
    class="text-body-main text-n-slate-11"
  >
    {{ t('AGENT_MGMT.SETTINGS.ADMIN') }}
  </p>
  <form v-else class="max-w-4xl space-y-4" @submit.prevent="save">
    <p class="text-body-main text-n-slate-11">
      {{
        readOnly
          ? t('AGENT_MGMT.SETTINGS.SELF')
          : t('AGENT_MGMT.EDIT.FORM.PERMISSIONS.DESC')
      }}
    </p>
    <fieldset class="grid gap-x-8 sm:grid-cols-2" :disabled="busy || readOnly">
      <legend class="sr-only">
        {{ t('AGENT_MGMT.LIST.AVAILABLE_PERMISSIONS') }}
      </legend>
      <label
        v-for="key in visiblePermissions"
        :key="key"
        class="flex items-center gap-3 py-3 text-body-main border-b border-n-weak"
      >
        <input
          v-model="selected"
          type="checkbox"
          class="size-4 shrink-0 accent-n-brand"
          :value="key"
        />
        {{ t(`AGENT_MGMT.PERMISSIONS.${key.toUpperCase()}`) }}
      </label>
    </fieldset>
    <Button
      v-if="!readOnly"
      type="submit"
      :is-loading="busy"
      :disabled="busy || !dirty"
      :label="t('AGENT_MGMT.SETTINGS.SAVE')"
    />
  </form>
</template>
