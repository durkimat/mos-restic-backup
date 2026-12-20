<template>
  <div v-if="reason && reason.test && action" class="d-flex flex-wrap align-center mt-1" style="gap: 6px" data-test="reason-actions">
    <v-btn v-if="action.fn" size="x-small" variant="tonal" prepend-icon="mdi-refresh" :loading="busy === 'retest'" data-test="retest" @click="retest">Test again</v-btn>
    <v-btn v-if="reason.level === 'warn' && !reason.snoozed" size="x-small" variant="text" prepend-icon="mdi-bell-sleep-outline" :loading="busy === 'snooze'" data-test="snooze" @click="snooze">Snooze until the next test</v-btn>
    <v-btn v-if="action.off && !confirmOff" size="x-small" variant="text" prepend-icon="mdi-toggle-switch-off-outline" data-test="turn-off" @click="confirmOff = true">Turn this test off</v-btn>
    <template v-if="confirmOff">
      <span class="text-caption">Stop running this test?</span>
      <v-btn size="x-small" color="warning" variant="tonal" :loading="busy === 'off'" data-test="turn-off-yes" @click="turnOff">Yes, turn it off</v-btn>
      <v-btn size="x-small" variant="text" @click="confirmOff = false">Keep it</v-btn>
    </template>
  </div>
</template>

<script setup>
// What you can do about a test that failed (or is due): run it again (a pass clears it), snooze it until the next
// result, or switch the test off if you no longer want it. Nothing here hides a problem for good.
import { ref, computed } from 'vue';
import { TEST_ACTIONS } from '../lib/health.js';
import { fetchSettings, saveSettings, runAction } from '../status.js';

const props = defineProps({ reason: Object });
const emit = defineEmits(['changed', 'confirm-test']);
const busy = ref(''); const confirmOff = ref(false);
const action = computed(() => (props.reason && TEST_ACTIONS[props.reason.test]) || null);
async function retest() {
  if (action.value.confirm) { emit('confirm-test', props.reason.test); return; }
  busy.value = 'retest'; try { await runAction(action.value.fn, 'Test again'); } finally { busy.value = ''; emit('changed'); }
}
async function snooze() {
  busy.value = 'snooze';
  try { const s = await fetchSettings(); s.ui = s.ui || {}; s.ui.snoozed = { ...(s.ui.snoozed || {}), [props.reason.test]: props.reason.finished }; await saveSettings(s); } finally { busy.value = ''; emit('changed'); }
}
async function turnOff() {
  busy.value = 'off';
  try { const s = await fetchSettings(); const [a, b] = action.value.off; s[a] = s[a] || {}; s[a][b] = false; await saveSettings(s); } finally { busy.value = ''; confirmOff.value = false; emit('changed'); }
}
</script>
