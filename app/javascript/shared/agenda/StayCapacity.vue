<script setup>
defineProps({ maxGuests: { type: Number, required: true } });
</script>

<template>
  <span class="flex items-center gap-1 text-sm font-medium text-n-slate-11">
    <span class="i-lucide-users size-4 shrink-0" aria-hidden="true" />
    {{ $t('AGENDA.CAPACITY', maxGuests) }}
  </span>
</template>
