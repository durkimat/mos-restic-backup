<template>
  <v-dialog :model-value="modelValue" max-width="560" scrollable @update:model-value="$emit('update:modelValue', $event)">
    <v-card data-test="jobs-sheet">
      <v-card-title class="d-flex align-center" style="gap: 8px"><v-icon>mdi-sync</v-icon> Running jobs <v-spacer /><v-btn icon="mdi-close" variant="text" size="small" aria-label="Close" @click="$emit('update:modelValue', false)" /></v-card-title>
      <v-card-text>
        <div v-if="!rows.length" class="text-body-2 py-4" data-test="jobs-none"><v-icon color="success" size="small">mdi-check-circle-outline</v-icon> Nothing is running right now.</div>
        <JobRow v-for="j in rows" :key="j.id" :job="j" :quiet="quietSec[j.id] || 0" :now="nowIso" link @open="(p) => { $emit('update:modelValue', false); $emit('go', p); }" />
        <div class="text-caption mt-3">This list refreshes every few seconds while something is running. A job that shows the same numbers for 5 minutes is flagged.</div>
      </v-card-text>
    </v-card>
  </v-dialog>
</template>

<script setup>
import JobRow from './JobRow.vue';
defineProps({ modelValue: Boolean, rows: { type: Array, default: () => [] }, quietSec: { type: Object, default: () => ({}) }, nowIso: { type: String, default: '' } });
defineEmits(['update:modelValue', 'go']);
</script>
