<template>
  <v-card v-if="ready.length" class="pa-4 mb-4" data-test="updates-ready">
    <div class="d-flex align-center mb-2" style="gap: 8px"><v-icon color="warning">mdi-arrow-up-circle-outline</v-icon><strong class="flex-grow-1">{{ ready.length }} app update{{ ready.length === 1 ? '' : 's' }} ready</strong>
      <v-btn v-if="ready.length > 1" size="x-small" variant="tonal" color="primary" class="mr-1" :disabled="!!u.running.value || u.queue.active" data-test="ready-update-all" @click="u.requestAll()">Update all</v-btn>
      <v-btn size="x-small" variant="text" @click="$emit('go', { tab: 'apps' })">All apps</v-btn></div>
    <div v-for="a in ready" :key="a.name" class="d-flex align-center py-1" style="gap: 8px" data-test="ready-row">
      <span class="flex-grow-1"><b>{{ a.name }}</b><span class="text-caption ml-2">{{ a.version ? `now ${a.version}` : '' }}{{ a.dependants.length ? ` · also stops ${a.dependants.join(', ')}` : '' }}</span></span>
      <v-btn size="small" color="primary" variant="flat" :disabled="!!u.running.value || u.queue.active" data-test="ready-update" @click="u.request(a)">Update</v-btn>
    </div>
    <UpdateRun :u="u" class="mt-2" />
    <UpdateConfirm :u="u" /><UpdateAllConfirm :u="u" />
  </v-card>
  <UpdateRun v-else-if="u.run.kind" :u="u" />
</template>

<script setup>
import { computed } from 'vue';
import UpdateRun from './UpdateRun.vue';
import UpdateConfirm from './UpdateConfirm.vue';
import UpdateAllConfirm from './UpdateAllConfirm.vue';

const props = defineProps({ u: Object });
defineEmits(['go']);
const ready = computed(() => props.u.model.value.apps.filter((a) => a.update.available && a.update.can));
</script>
