<script setup>
import { computed, onMounted, ref } from 'vue';
import api from 'dashboard/api/agenda';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { bookingOrigin } from './bookingFilters';
import { linkVariable, messageText } from './bookingRule';
defineProps({ invalid: Boolean });
const rule = defineModel({ type: Object, required: true });
const text = computed(() => messageText(rule.value));
const templates = ref([]);
const choice = ref(null);
const failed = ref(false);
onMounted(async () => {
  try {
    const { data } = await api.read('message_templates');
    templates.value = data.templates.filter(
      item => item.purpose === 'confirmation'
    );
  } catch {
    failed.value = true;
  }
});
function applyTemplate() {
  if (!choice.value) return;
  rule.value.actions[0].action_params = choice.value.body + '\n' + linkVariable;
  choice.value = null;
}
function insertLink() {
  rule.value.actions[0].action_params = [text.value.trimEnd(), linkVariable]
    .filter(Boolean)
    .join(' ');
}
</script>

<template>
  <div class="space-y-2 text-sm">
    <div
      v-if="bookingOrigin(rule) === 'public'"
      class="flex flex-wrap items-center gap-2"
    >
      <p v-if="failed" class="text-n-ruby-11">
        {{ $t('AGENDA.LOCAL_LOAD_ERROR') }}
      </p>
      <template v-else-if="templates.length">
        <select
          v-model="choice"
          class="!mb-0 !w-56"
          :aria-label="$t('AGENDA.LOCAL_PICK')"
        >
          <option disabled :value="null">{{ $t('AGENDA.LOCAL_PICK') }}</option>
          <option v-for="item in templates" :key="item.id" :value="item">
            {{ item.name }}
          </option>
        </select>
        <NextButton
          sm
          slate
          faded
          type="button"
          :disabled="!choice"
          :label="
            $t(text ? 'AGENDA.LOCAL_REPLACE' : 'AGENDA.LOCAL_USE_TEMPLATE')
          "
          @click="applyTemplate"
        />
        <p v-if="choice" class="w-full whitespace-pre-wrap break-words">
          {{ choice.body }} · {{ $t('AGENDA.LOCAL_PRIVATE') }}
        </p>
      </template>
    </div>
    <p v-if="text.includes(linkVariable)" class="text-n-brand">
      {{ $t('AGENDA.PREVIEW_LINK') }}
    </p>
    <NextButton
      v-else-if="bookingOrigin(rule) === 'public'"
      sm
      blue
      faded
      icon="i-lucide-link"
      :label="$t('AGENDA.INSERT_LINK')"
      @click="insertLink"
    />
    <p :class="invalid ? 'text-n-ruby-11' : 'text-n-slate-11'">
      {{ $t('AGENDA.LINK_POLICY') }}
    </p>
  </div>
</template>
