<template>
  <v-card v-if="ready.length" class="pa-3 mb-4" data-test="updates-ready">
    <div class="d-flex align-center flex-wrap" style="gap: 8px"><v-icon color="warning">mdi-arrow-up-circle-outline</v-icon><strong class="flex-grow-1">{{ ready.length }} app update{{ ready.length === 1 ? '' : 's' }} ready</strong>
      <v-btn size="small" variant="tonal" color="primary" append-icon="mdi-chevron-right" data-test="ready-open" @click="$emit('go', { tab: 'apps' })">Open Apps</v-btn></div>
    <UpdateRun :u="u" class="mt-2" />
  </v-card>
  <UpdateRun v-else-if="u.run.kind" :u="u" />
</template>

<script setup>
import { computed } from 'vue';
import UpdateRun from './UpdateRun.vue';

const props = defineProps({ u: Object });
defineEmits(['go']);
const ready = computed(() => props.u.model.value.apps.filter((a) => a.update.available && a.update.can));
</script>
