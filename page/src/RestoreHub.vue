<template>
  <div data-test="restore-hub">
    <div v-if="section" class="d-flex align-center mb-3" style="gap: 8px">
      <v-btn icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to Restore" data-test="sec-back" @click="$emit('section', '')" />
      <h3 class="text-h6">{{ TITLES[section] }}</h3>
    </div>
    <template v-else>
      <h3 class="text-h6 mb-2">What do you need back?</h3>
      <template v-for="g in GROUPS" :key="g.title">
        <h4 v-if="g.title" class="mt-3 mb-2">{{ g.title }}</h4>
        <v-card class="px-3">
          <button v-for="s in g.items" :key="s.id" type="button" class="set-row" :data-test="s.proof ? 'proof-' + s.proof : 'sec-' + s.id" @click="$emit('section', s.id)">
            <v-icon size="small">{{ s.icon }}</v-icon><span class="flex-grow-1">{{ s.label }}<span class="text-caption d-block">{{ s.text }}</span></span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
          </button>
          <button v-if="g.title === 'Could you recover?'" type="button" class="set-row" data-test="sec-recovery" @click="$emit('section', 'recovery')">
            <v-icon size="small">mdi-play-circle-outline</v-icon><span class="flex-grow-1">Run a test or see the details</span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
          </button>
        </v-card>
      </template>
      <v-card class="px-3 mt-3">
        <button type="button" class="set-row" :aria-expanded="checklist ? 'true' : 'false'" data-test="emergency-open" @click="checklist = !checklist">
          <v-icon size="small">mdi-lifebuoy</v-icon><span class="flex-grow-1">Emergency checklist<span class="text-caption d-block">Read or download it before you need it</span></span><v-icon size="small" aria-hidden="true">{{ checklist ? 'mdi-chevron-up' : 'mdi-chevron-down' }}</v-icon>
        </button>
        <div v-if="checklist" class="pb-3" data-test="emergency">
          <ol class="pl-4 text-body-2"><li v-for="e in list" :key="e[0]" class="mb-1"><b>{{ e[0] }}</b> {{ e[1] }}</li></ol>
          <v-btn size="small" variant="outlined" prepend-icon="mdi-download" data-test="emergency-download" @click="download">Download this list</v-btn>
          <div class="text-caption mt-1">If the NAS is down this page does not load, so keep a copy somewhere else.</div>
        </div>
      </v-card>
    </template>
    <template v-if="section === 'files'">
      <v-btn-toggle v-model="source" mandatory density="compact" divided class="mb-3" data-test="files-source">
        <v-btn value="backup" prepend-icon="mdi-cloud-upload-outline" data-test="src-backup">From a backup</v-btn>
        <v-btn value="undo" prepend-icon="mdi-history" data-test="src-undo">From an undo point (instant)</v-btn>
      </v-btn-toggle>
      <Restore v-if="source === 'backup'" :initial-dest="initialDest" />
      <UndoPick v-else />
    </template>
    <PutAppBack v-else-if="section === 'app'" />
    <Snapshots v-else-if="section === 'undo'" part="folders" :focus="focus" />
    <RecoveryProof v-else-if="section === 'recovery'" @go="$emit('go', $event)" />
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
import Snapshots from './Snapshots.vue';
import RecoveryProof from './panels/RecoveryProof.vue';
import Restore from './Restore.vue';
import PutAppBack from './panels/PutAppBack.vue';
import UndoPick from './panels/UndoPick.vue';
import WorstGuide from './panels/WorstGuide.vue';
import { emergency, emergencyText } from './lib/emergency.js';
import { confidence } from './lib/health.js';
import { RISKS } from './lib/risks.js';
import { fetchStatus, fetchSettings, ago } from './status.js';

defineProps({ section: { type: String, default: '' }, initialDest: { type: String, default: '' }, focus: { type: String, default: '' } });
defineEmits(['section', 'go']);
const PROOF = [['app', 'An app'], ['pool', 'A pool'], ['boot', 'The boot flash'], ['all', 'The whole NAS']];
const proofRows = computed(() => {
  const list = status.value ? confidence(status.value).list : [];
  return PROOF.map(([id, label]) => {
    const t = list.filter((x) => RISKS.find((r) => r.id === id).tests.includes(x.id));
    const done = t.filter((x) => x.state === 'passed' || x.state === 'old'); const newest = done.map((x) => x.finished).filter(Boolean).sort().pop();
    const failed = t.some((x) => x.state === 'failed');
    const text = failed ? 'A test failed' : !done.length ? 'Not tested yet' : `${done.length < t.length ? 'Partly tested' : 'Tested'}${newest ? ' ' + ago(newest, status.value.now) : ''}`;
    return { id: 'recovery', proof: id, label, text, icon: failed ? 'mdi-alert' : !done.length ? 'mdi-help-circle-outline' : done.length < t.length ? 'mdi-circle-half-full' : 'mdi-check-circle' };
  });
});
const undoText = computed(() => {
  const p = (status.value && status.value.snapshots && status.value.snapshots.summary && status.value.snapshots.summary.policies) || [];
  const newest = Math.max(0, ...p.map((x) => x.newest_epoch || 0));
  return p.length ? `Browse ${p.length} folder${p.length === 1 ? '' : 's'}${newest ? ' · newest ' + ago(new Date(newest * 1000).toISOString(), status.value.now) : ''}` : 'Get files back, or change how often they are taken';
});
const lastText = computed(() => { const l = status.value && status.value.last_restore; return l ? `${l.files} items, ${ago(l.finished, status.value.now)}` : 'Nothing restored yet'; });
const GROUPS = computed(() => [
  { title: '', items: [
    { id: 'files', label: 'Some files', text: 'From a backup or an undo point', icon: 'mdi-file-restore-outline' },
    { id: 'app', label: 'One app', text: 'Put it back as it was', icon: 'mdi-application-import' },
    { id: 'worst', label: 'Something broke badly', text: 'A disk, a pool, the boot flash or the whole NAS', icon: 'mdi-alert-outline' },
  ] },
  { title: 'Undo points', items: [{ id: 'undo', label: 'Folders with undo points', text: undoText.value, icon: 'mdi-camera-timer' }] },
  { title: 'Could you recover?', items: proofRows.value },
  { title: 'Record', items: [{ id: 'last', label: 'Last restore', text: lastText.value, icon: 'mdi-history' }] },
]);
const TITLES = { files: 'Some files', app: 'Put an app back', worst: 'Something broke badly', undo: 'Undo points', recovery: 'Could you recover?', last: 'Last restore' };
const checklist = ref(false);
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

<style scoped>
.set-row { display: flex; align-items: center; gap: 10px; width: 100%; min-height: 52px; padding: 6px 0; text-align: left; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.2); color: inherit; font: inherit; cursor: pointer; }
.set-row:first-child { border-top: 0; }
.set-row:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
</style>
