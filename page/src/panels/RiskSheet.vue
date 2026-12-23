<template>
  <v-dialog :model-value="!!risk" max-width="520" :fullscreen="xs" @update:model-value="$emit('close')">
    <v-card v-if="risk" class="pa-4" data-test="risk-sheet">
      <div class="d-flex align-center mb-1" style="gap: 8px"><v-icon>{{ risk.icon }}</v-icon><strong class="flex-grow-1 text-subtitle-1">{{ risk.title }}</strong></div>
      <div class="text-body-2 mb-3"><b>What would happen:</b> {{ risk.happens }}</div>
      <div class="text-caption mb-1">The safeguards for this</div>
      <div v-for="t in myTiles" :key="t.id" class="srow" :data-test="'risk-tile-' + t.id">
        <v-icon size="small" :color="t.use ? undefined : 'grey'">{{ t.icon }}</v-icon>
        <span class="flex-grow-1">{{ t.label }}</span>
        <span class="text-caption">{{ t.use ? (BADGE[t.badge] || 'In use') : t.id === 'boot' ? 'Not scheduled' : 'Not in use' }}</span>
      </div>
      <div class="text-caption mt-3 mb-1">How we know they work</div>
      <div v-for="t in myTests" :key="t.id" class="srow" :data-test="'risk-test-' + t.id">
        <v-icon size="small" :color="ICON[t.state] && ICON[t.state][1]">{{ (ICON[t.state] || ['mdi-decagram-outline'])[0] }}</v-icon>
        <span class="flex-grow-1">{{ t.title }}<span class="text-caption d-block">{{ WORD[t.state] || t.state }}{{ t.finished ? ` ${ago(t.finished, status.now)}` : '' }} · {{ t.how }}</span></span>
        <v-btn v-if="actionOf(t) && actionOf(t).fn && !actionOf(t).confirm" size="x-small" variant="tonal" :loading="busy === t.id" :data-test="'risk-run-' + t.id" @click="run(t)">Test now</v-btn>
      </div>
      <v-card-actions class="px-0 mt-2"><v-spacer /><v-btn variant="text" @click="$emit('close')">Close</v-btn><v-btn color="primary" variant="tonal" data-test="risk-open" @click="$emit('go', risk.open)">{{ risk.openText }}</v-btn></v-card-actions>
    </v-card>
  </v-dialog>
</template>

<script setup>
import { ref, computed } from 'vue';
import { useDisplay } from 'vuetify';
import { TEST_ACTIONS, tests } from '../lib/health.js';
import { runAction, ago } from '../status.js';

const props = defineProps({ risk: Object, tiles: Array, status: Object });
const emit = defineEmits(['close', 'go', 'changed']);
const { xs } = useDisplay();
const busy = ref('');
const BADGE = { ok: 'Working', run: 'Running now', wait: 'Waiting for its first run', you: 'You choose when', note: 'Note', warn: 'Needs attention', bad: 'Problem' };
const WORD = { passed: 'Passed', old: 'Passed a while ago', due: 'Check due', failed: 'Failed', waiting: 'Waiting', notyet: 'Not tested yet', partly: 'Partly tested', you: 'You choose when', snoozed: 'Failed, snoozed' };
const ICON = { passed: ['mdi-check-decagram', 'success'], old: ['mdi-check-decagram-outline', undefined], failed: ['mdi-alert', 'warning'], due: ['mdi-calendar-alert', 'info'], partly: ['mdi-progress-check', undefined], waiting: ['mdi-pause-circle-outline', undefined], snoozed: ['mdi-bell-sleep-outline', undefined] };
const myTiles = computed(() => (props.risk ? props.risk.tiles.map((id) => (props.tiles || []).find((t) => t.id === id)).filter(Boolean) : []));
const myTests = computed(() => (props.risk ? tests(props.status || {}).filter((t) => props.risk.tests.includes(t.id)) : []));
const actionOf = (t) => TEST_ACTIONS[t.id];
async function run(t) { busy.value = t.id; try { await runAction(actionOf(t).fn, `Test: ${t.title}`); } finally { busy.value = ''; emit('changed'); } }
</script>

<style scoped>
.srow { display: flex; align-items: center; gap: 10px; padding: 6px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
</style>
