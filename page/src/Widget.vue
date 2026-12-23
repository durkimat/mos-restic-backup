<template>
  <v-card variant="tonal" :color="color" class="pa-3" :href="PAGE" data-test="widget" @click="open">
    <div class="d-flex align-center mb-1">
      <v-icon class="mr-2">{{ icon }}</v-icon>
      <strong class="flex-grow-1">{{ headline }}</strong>
      <v-icon size="small" title="Open the plugin page" data-test="widget-open">mdi-chevron-right</v-icon>
    </div>
    <div v-if="error" class="text-caption">Status unavailable</div>
    <div v-else style="color: rgb(var(--v-theme-on-surface))">
      <div class="text-body-2">{{ sum.reasons.length ? sum.reasons[0] : sum.state === 'protected' ? 'Everything is backed up' : sum.title }}</div>
      <div v-for="t in sum.strips" :key="t" class="text-caption"><v-icon size="x-small" class="mr-1">mdi-sync</v-icon>{{ t }}</div>
      <div v-if="sum.testsNote && sum.level === 'ok'" class="text-caption text-medium-emphasis">{{ sum.testsNote }}</div>
      <div v-for="d in rows" :key="d.id" class="text-caption d-flex align-center mt-1">
        <v-icon :color="levelColor[d.level]" size="x-small" class="mr-1">mdi-circle</v-icon>
        <span class="flex-grow-1">{{ d.name }}</span><span>{{ d.lastOk ? ago(d.lastOk, status.now) : 'never' }}</span>
      </div>
      <div v-if="snap.level !== 'none'" class="text-caption d-flex align-center mt-1">
        <v-icon :color="levelColor[snap.level]" size="x-small" class="mr-1">mdi-circle</v-icon>
        <span class="flex-grow-1">Undo points</span><span>{{ snap.newest ? ago(snap.newest, status.now) : 'none yet' }}</span>
      </div>
      <div v-if="next" class="text-caption mt-1">Next backup: {{ next.toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' }) }}</div>
    </div>
  </v-card>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import { fetchStatus, summarize, snapshotHealth, destinationRows, nextBackup, ago, levelColor } from './status.js';

const status = ref(null);
const error = ref(false);
const sum = computed(() => summarize(status.value));
const rows = computed(() => destinationRows(status.value));
const snap = computed(() => snapshotHealth(status.value));
const next = computed(() => nextBackup(status.value));
const headline = computed(() => ({ protected: sum.value.notes.length ? 'Protected · 1 note' : 'Protected', attention: 'Needs attention', problem: 'Problem', starting: 'Getting started', unset: 'Not set up', unknown: "Can't read status" }[sum.value.state]));
const color = computed(() => ({ ok: 'success', warn: 'warning', bad: 'error', none: sum.value.state === 'starting' ? 'info' : 'grey' }[sum.value.level]));
const icon = computed(() => ({ protected: 'mdi-shield-check', attention: 'mdi-shield-alert', problem: 'mdi-shield-off', starting: 'mdi-shield-outline', unset: 'mdi-shield-plus-outline', unknown: 'mdi-shield-sync-outline' }[sum.value.state]));
// The widget lives inside the MOS page, whose router listens for browser history changes: go to the plugin page without a reload.
// A click with a modifier key (new tab) keeps the normal link behaviour.
const PAGE = `/plugins/${__PLUGIN_NAME_ID__}`;
function open(e) {
  if (e.defaultPrevented || e.button > 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
  e.preventDefault();
  try { window.history.pushState({}, '', PAGE); window.dispatchEvent(new PopStateEvent('popstate', { state: {} })); } catch (err) { window.location.assign(PAGE); }
}
let timer;
async function load() { try { status.value = await fetchStatus(); error.value = false; } catch (e) { error.value = true; } }
onMounted(() => { load(); timer = setInterval(load, 60000); });
onUnmounted(() => clearInterval(timer));
</script>
