<template>
  <div data-test="path">
    <h3 class="text-subtitle-1 mb-2">What is protected, how we know, what happens if it breaks</h3>
    <div class="path">
      <v-card class="pa-3 col" data-test="path-protect">
        <div class="head"><v-icon color="success">mdi-shield-check-outline</v-icon><strong>Protect</strong></div>
        <div v-for="l in protect" :key="l" class="text-body-2 mb-1">{{ l }}</div>
      </v-card>
      <v-icon class="arrow" aria-hidden="true">mdi-arrow-right</v-icon>
      <v-card class="pa-3 col" data-test="path-test">
        <div class="head"><v-icon>mdi-check-decagram-outline</v-icon><strong>Test</strong></div>
        <div class="text-body-2 mb-2" data-test="confidence">{{ conf.line }}</div>
        <div class="seg" role="img" :aria-label="conf.line"><span v-for="t in conf.list" :key="t.id" class="s" :class="'s-' + t.state" :title="t.title + ': ' + t.state" /></div>
        <div v-for="t in conf.list" :key="t.id" class="text-caption d-flex align-center" style="gap: 6px"><v-icon size="14" :color="color(t)">{{ icon(t) }}</v-icon>{{ t.title }}</div>
      </v-card>
      <v-icon class="arrow" aria-hidden="true">mdi-arrow-right</v-icon>
      <v-card class="pa-3 col" data-test="path-recover">
        <div class="head"><v-icon color="primary">mdi-lifebuoy</v-icon><strong>If it breaks</strong></div>
        <button v-for="r in RISKS" :key="r.id" type="button" class="risk" :data-test="'risk-' + r.id" @click="$emit('risk', r)"><v-icon size="small">{{ r.icon }}</v-icon><span><b>{{ r.title }}.</b> {{ r.happens }}</span></button>
        <v-btn size="small" variant="tonal" class="mt-1" prepend-icon="mdi-book-open-variant" data-test="guide" @click="$emit('go', { tab: 'restore', path: 'restore/worst' })">Open the recovery help</v-btn>
      </v-card>
    </div>
  </div>
</template>

<script setup>
import { computed } from 'vue';
import { confidence } from '../lib/health.js';
import { RISKS } from '../lib/risks.js';
import { ago } from '../status.js';

const props = defineProps({ status: Object, tiles: Array });
defineEmits(['go', 'risk']);
const conf = computed(() => confidence(props.status));
const used = (id) => (props.tiles || []).find((t) => t.id === id && t.use);
const protect = computed(() => {
  const s = props.status || {}; const out = [];
  const t = (id) => (props.tiles || []).find((x) => x.id === id);
  if (used('undo')) out.push(`Undo points: ${t('undo').lines[0]}`);
  if (used('local')) out.push(`Local backup: ${t('local').lines[0]}`);
  if (used('offsite')) out.push(`Off-site copy: ${t('offsite').lines[0]}`);
  if (used('spare')) out.push(`Spare boot flash: ${t('spare').lines[0]}`);
  if (used('flashcopy')) out.push(`Off-site flash copy: ${t('flashcopy').lines[0]}`);
  if (!out.length) out.push('Nothing is set up yet.');
  return out.map((x) => x.replace(/\s+/g, ' ').trim()).concat([]).filter(Boolean).map((x) => (s && x.length > 140 ? `${x.slice(0, 137)}…` : x));
});
const color = (t) => ({ passed: 'success', old: 'success', failed: 'warning', due: 'info' }[t.state]);
const icon = (t) => ({ passed: 'mdi-check-decagram', old: 'mdi-check-decagram', failed: 'mdi-alert', partly: 'mdi-progress-check', waiting: 'mdi-pause-circle-outline', due: 'mdi-calendar-alert', you: 'mdi-account-check-outline' }[t.state] || 'mdi-decagram-outline');
void ago;
</script>

<style scoped>
.risk { display: flex; gap: 8px; align-items: flex-start; text-align: left; width: 100%; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); padding: 8px 2px; color: inherit; font: inherit; font-size: 13px; cursor: pointer; }
.risk:hover, .risk:focus-visible { background: rgba(var(--v-theme-primary), 0.06); outline: none; }
.path { display: flex; align-items: stretch; gap: 8px; flex-direction: column; }
.arrow { align-self: center; transform: rotate(90deg); }
.col { flex: 1; min-width: 0; }
.head { display: flex; align-items: center; gap: 8px; margin-bottom: 8px; }
@media (min-width: 900px) { .path { flex-direction: row; } .arrow { transform: none; } }
.seg { display: flex; gap: 3px; margin-bottom: 8px; }
.s { flex: 1; height: 8px; border-radius: 4px; background: rgba(var(--v-border-color), 0.35); }
.s-passed, .s-old { background: rgb(var(--v-theme-success)); }
.s-partly { background: linear-gradient(90deg, rgb(var(--v-theme-success)) 50%, rgba(var(--v-border-color), 0.35) 50%); }
.s-waiting { background: repeating-linear-gradient(45deg, rgba(var(--v-border-color), 0.6) 0 4px, transparent 4px 8px); }
.s-failed { background: rgb(var(--v-theme-warning)); }
.s-due { background: rgb(var(--v-theme-info)); }
.s-notyet, .s-you { background: transparent; border: 1.5px dashed rgba(var(--v-border-color), 0.7); }
</style>
