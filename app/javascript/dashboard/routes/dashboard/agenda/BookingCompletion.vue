<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import api from 'dashboard/api/agenda';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  event: { type: Object, required: true },
  messaging: Boolean,
});
const emit = defineEmits(['refresh']);
const { t } = useI18n();
const busy = ref(false);
const confirm = ref(false);
const options = ref(null);
const pick = ref(null);
const selected = computed(() =>
  options.value?.templates.find(item => item.id === pick.value)
);
const path = computed(() => 'events/' + props.event.id + '/');
async function run(action) {
  if (busy.value) return;
  busy.value = true;
  try {
    if (action === 'review_options') {
      const { data } = await api.read(path.value + action);
      options.value = data;
      pick.value = data.templates.length === 1 ? data.templates[0].id : null;
      return;
    }
    const payload =
      action === 'send_review'
        ? {
            revision: options.value.revision,
            template_id: selected.value.id,
            version: selected.value.version,
          }
        : {};
    await api.save(path.value + action, payload);
    useAlert(
      t(
        action === 'complete' ? 'AGENDA.LOCAL_COMPLETED' : 'AGENDA.LOCAL_QUEUED'
      )
    );
    emit('refresh');
  } catch {
    options.value = null;
    useAlert(t('AGENDA.LOCAL_CHANGED'));
    emit('refresh');
  } finally {
    busy.value = false;
    confirm.value = false;
  }
}
</script>

<template>
  <div
    v-if="event.completed_at || Date.parse(event.starts_at) <= Date.now()"
    class="flex w-full flex-wrap items-center gap-2 text-sm"
  >
    <template v-if="!event.completed_at">
      <Button
        v-if="!confirm"
        sm
        slate
        faded
        icon="i-lucide-circle-check"
        :label="t('AGENDA.LOCAL_COMPLETE')"
        @click="confirm = true"
      />
      <template v-else>
        <p>{{ t('AGENDA.LOCAL_COMPLETE_HINT') }}</p>
        <Button
          sm
          :disabled="busy"
          :label="t('AGENDA.LOCAL_COMPLETE')"
          @click="run('complete')"
        />
        <Button
          sm
          slate
          ghost
          :label="t('AGENDA.CANCEL')"
          @click="confirm = false"
        />
      </template>
    </template>
    <template v-else>
      <span class="text-n-teal-11">{{ t('AGENDA.LOCAL_COMPLETED') }}</span>
      <template v-if="messaging">
        <span v-if="event.review_sent_at">{{ t('AGENDA.LOCAL_QUEUED') }}</span>
        <span v-else-if="!event.linked">{{
          t('AGENDA.LOCAL_LINK_FIRST')
        }}</span>
        <Button
          v-else-if="!options"
          sm
          faded
          slate
          icon="i-lucide-star"
          :disabled="busy"
          :label="t('AGENDA.LOCAL_ASK')"
          @click="run('review_options')"
        />
        <div v-else class="w-full p-3 space-y-3 rounded-lg bg-n-alpha-1">
          <template v-if="options.templates.length">
            <p>
              {{
                t('AGENDA.LOCAL_RECIPIENT', {
                  name: options.recipient,
                  inbox: options.inbox,
                  number: options.number,
                })
              }}
            </p>
            <select v-model="pick" :aria-label="t('AGENDA.LOCAL_PICK')">
              <option disabled :value="null">
                {{ t('AGENDA.LOCAL_PICK') }}
              </option>
              <option
                v-for="item in options.templates"
                :key="item.id"
                :value="item.id"
              >
                {{ item.name }}
              </option>
            </select>
            <p v-if="selected" class="whitespace-pre-wrap break-words">
              {{ selected.content }}
            </p>
            <Button
              sm
              :disabled="!selected || busy"
              :label="t('AGENDA.LOCAL_SEND')"
              @click="run('send_review')"
            />
          </template>
          <p v-else>{{ t('AGENDA.LOCAL_INELIGIBLE') }}</p>
          <Button
            sm
            slate
            ghost
            :disabled="busy"
            :label="t('AGENDA.CANCEL')"
            @click="options = null"
          />
        </div>
      </template>
    </template>
  </div>
</template>
