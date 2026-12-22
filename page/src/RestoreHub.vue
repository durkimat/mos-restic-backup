<template>
  <div data-test="restore-hub">
    <v-card v-if="xs" class="pa-4 mb-4" variant="tonal" color="warning" data-test="emergency">
      <h3 class="text-subtitle-1 mb-2"><v-icon class="mr-1">mdi-lifebuoy</v-icon>If something has gone wrong, do these first</h3>
      <ol class="pl-4 text-body-2"><li v-for="e in list" :key="e[0]" class="mb-1"><b>{{ e[0] }}</b> {{ e[1] }}</li></ol>
      <v-btn size="small" variant="outlined" prepend-icon="mdi-download" data-test="emergency-download" @click="download">Download this list</v-btn>
      <div class="text-caption mt-1">If the NAS is down this page does not load, so keep a copy somewhere else.</div>
    </v-card>
    <v-btn-toggle :model-value="section" mandatory divided density="comfortable" class="mb-4 flex-wrap" style="height: auto" @update:model-value="$emit('section', $event)">
      <v-btn v-for="s in SECTIONS" :key="s.id" :value="s.id" :prepend-icon="s.icon" :data-test="'sec-' + s.id">{{ s.label }}</v-btn>
    </v-btn-toggle>
    <template v-if="section === 'files'">
      <v-btn-toggle v-model="source" mandatory density="compact" divided class="mb-3" data-test="files-source">
        <v-btn value="backup" prepend-icon="mdi-cloud-upload-outline" data-test="src-backup">From a backup</v-btn>
        <v-btn value="undo" prepend-icon="mdi-history" data-test="src-undo">From an undo point (instant)</v-btn>
      </v-btn-toggle>
      <Restore v-if="source === 'backup'" :initial-dest="initialDest" />
      <UndoPick v-else />
    </template>
    <PutAppBack v-else-if="section === 'app'" />
    <WorstGuide v-else-if="section === 'worst'" :status="status" @section="$emit('section', $event)" />
    <div v-else-if="section === 'last'" data-test="last-restore">
      <v-card class="pa-4 mb-3">
        <h3 class="text-subtitle-1 mb-1">Last files restored</h3>
        <div v-if="status && status.last_restore" class="text-body-2">{{ status.last_restore.files }} items restored into <code>{{ status.last_restore.target }}</code>, {{ ago(status.last_restore.finished, status.now) }}.</div>
        <div v-else class="text-body-2">Nothing has been restored from here yet.</div>
      </v-card>
      <v-card class="pa-4">
        <h3 class="text-subtitle-1 mb-1">Last app put back</h3>
        <div v-if="status && status.recover && status.recover.last" class="text-body-2">{{ status.recover.last.app }} was put back from snapshot {{ status.recover.last.snapshot }} ({{ status.recover.last.repo }}) {{ ago(status.recover.last.finished, status.now) }}{{ status.recover.last.healthy === false ? ', but it did not become healthy' : '' }}.</div>
        <div v-else class="text-body-2">No app has been put back from here yet.</div>
      </v-card>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import { useDisplay } from 'vuetify';
import Restore from './Restore.vue';
import PutAppBack from './panels/PutAppBack.vue';
import UndoPick from './panels/UndoPick.vue';
import WorstGuide from './panels/WorstGuide.vue';
import { emergency, emergencyText } from './lib/emergency.js';
import { fetchStatus, fetchSettings, ago } from './status.js';

defineProps({ section: { type: String, default: 'files' }, initialDest: { type: String, default: '' } });
defineEmits(['section']);
const { xs } = useDisplay();
const SECTIONS = [
  { id: 'files', label: 'Get files back', icon: 'mdi-file-restore-outline' },
  { id: 'app', label: 'Put an app back', icon: 'mdi-application-import' },
  { id: 'worst', label: 'If the worst happens', icon: 'mdi-lifebuoy' },
  { id: 'last', label: 'Last restore', icon: 'mdi-history' },
];
const source = ref('backup');
const status = ref(null);
const destinations = ref([]);
const list = computed(() => emergency(destinations.value));
onMounted(async () => {
  try { status.value = await fetchStatus(); } catch (e) { /* no status yet */ }
  try { destinations.value = (await fetchSettings()).destinations || []; } catch (e) { /* the list still works without names */ }
});
function download() {
  const url = URL.createObjectURL(new Blob([emergencyText(destinations.value)], { type: 'text/plain' }));
  const a = document.createElement('a'); a.href = url; a.download = 'if-something-goes-wrong.txt'; document.body.appendChild(a); a.click(); a.remove(); URL.revokeObjectURL(url);
}
</script>
