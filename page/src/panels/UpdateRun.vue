<template>
  <v-card v-if="u.run.kind" class="pa-3 mb-3" variant="tonal" :color="u.run.result ? (u.run.result.state === 'ok' ? 'success' : 'error') : 'primary'" data-test="update-run">
    <div class="d-flex align-center" style="gap: 8px">
      <v-icon :class="{ spin: !u.run.result }">{{ u.run.result ? (u.run.result.state === 'ok' ? 'mdi-check-circle' : 'mdi-alert') : 'mdi-sync' }}</v-icon>
      <strong class="flex-grow-1">{{ u.run.kind === 'update' ? 'Updating' : 'Undoing the update of' }} {{ u.run.name }}<span v-if="u.queue.active && u.queue.names.length > 1" class="text-caption ml-2" data-test="queue-pos">{{ u.queue.index + 1 }} of {{ u.queue.names.length }}</span></strong>
      <v-btn v-if="u.run.result" size="x-small" variant="text" data-test="run-dismiss" @click="u.dismissRun()">Close</v-btn>
    </div>
    <div v-if="!u.run.result" class="stages mt-2" data-test="stages">
      <div v-for="(n, i) in STAGES" :key="n" class="stage" :class="{ done: i + 1 < stage, now: i + 1 === stage }"><span class="dot">{{ i + 1 < stage ? '✓' : i + 1 }}</span><span class="lbl">{{ n }}</span></div>
    </div>
    <v-progress-linear v-if="!u.run.result" :indeterminate="u.run.pct === null" :model-value="u.run.pct || 0" class="mt-2" data-test="pct" />
    <div v-if="!u.run.result" class="text-caption mt-1" data-test="step">{{ u.run.step || 'Starting…' }}</div>
    <div v-if="u.run.result" class="text-body-2 mt-1" data-test="update-result">{{ u.run.result.message }}</div>
    <div v-if="!u.queue.active && u.queue.names.length > 1" class="text-body-2 mt-1" data-test="queue-summary">{{ u.queue.stopped ? `Updated ${u.queue.done.length} of ${u.queue.names.length}. Stopped at ${u.queue.stopped} The rest were not touched.` : `All ${u.queue.names.length} apps were updated: ${u.queue.done.join(', ')}.` }}</div>
    <v-btn v-if="u.run.log.length" size="x-small" variant="text" class="mt-1" data-test="run-log-toggle" @click="show = !show">{{ show ? 'Hide the log' : 'Show the log' }}</v-btn>
    <pre v-if="show && u.run.log.length" class="runlog" data-test="update-log">{{ u.logText(u.run.log) }}</pre>
  </v-card>
</template>

<script setup>
import { ref, computed } from 'vue';
import { updateStage, STAGES } from '../lib/apps.js';

const props = defineProps({ u: Object });
const show = ref(false);
const stage = computed(() => updateStage(props.u.run.step, props.u.run.pct));
</script>

<style scoped>
.stages { display: flex; gap: 4px; }
.stage { flex: 1; display: flex; flex-direction: column; align-items: center; gap: 2px; font-size: 11px; opacity: 0.55; text-align: center; }
.stage.done, .stage.now { opacity: 1; }
.dot { width: 22px; height: 22px; border-radius: 50%; border: 2px solid currentColor; display: inline-flex; align-items: center; justify-content: center; font-size: 12px; }
.stage.done .dot { background: currentColor; }
.stage.done .dot { color: rgb(var(--v-theme-surface)); }
.stage.done .dot, .stage.now .dot { font-weight: 700; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
.runlog { font-size: 12px; line-height: 1.4; max-height: 220px; overflow: auto; white-space: pre-wrap; word-break: break-word; padding: 8px; border-radius: 4px; background: rgba(var(--v-theme-on-surface), 0.06); }
@media (max-width: 600px) { .runlog { max-height: 55vh; } }
</style>
