<template>
  <div data-test="recovery">
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">{{ error }}</v-alert>
    <v-expansion-panels multiple variant="accordion" class="mb-4" data-test="readiness">
      <v-expansion-panel v-for="i in ready" :key="i.id" eager :data-test="'ready-' + i.id">
        <v-expansion-panel-title>
          <v-icon :color="readyColor[i.state]" size="small" class="mr-3">{{ readyIcon[i.state] }}</v-icon>
          <span class="flex-grow-1"><b>{{ i.title }}</b><span class="d-block text-caption">{{ i.state === 'ok' && i.proven ? 'Proven ' + ago(i.proven, status && status.now) : readyWord[i.state] }}</span></span>
        </v-expansion-panel-title>
        <v-expansion-panel-text>
          <div class="text-body-2">{{ i.detail }}</div>
          <div class="text-caption mt-1">How: {{ i.how }}</div>
          <template v-if="i.id === 'config' && rv && rv.finished"><div class="text-caption mt-1">Spot check: {{ rv.result }}, {{ ago(rv.finished, status.now) }}<span v-if="rv.identical != null"> ({{ rv.identical }} files identical)</span></div></template>
          <div v-if="i.id === 'kit'" class="d-flex align-center mt-2" style="gap: 8px; max-width: 520px">
            <v-text-field v-model="kitPw" type="password" density="compact" hide-details label="Password from your password manager" autocomplete="off" data-test="kit-input" />
            <v-btn size="small" color="primary" :disabled="!kitPw" :loading="busy === 'kit'" @click="checkKit" data-test="kit-btn">Check</v-btn>
          </div>
          <div v-if="i.id === 'kit'" class="text-caption mt-1">It is checked and then forgotten; it is not stored.</div>
          <v-alert v-if="i.id === 'kit' && kitNote" :type="kitNote.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mt-2" data-test="kit-note">{{ kitNote.text }}</v-alert>
          <div class="d-flex flex-wrap mt-3" style="gap: 8px" data-test="rehearse-buttons">
            <v-btn v-for="b in buttons(i.id)" :key="b.fn" size="small" variant="outlined" :color="b.color" :loading="busy === b.fn" :disabled="b.fn === 'run_boot_test' && !!(status && status.boot_test_run)" :data-test="b.test" @click="b.fn === 'run_boot_test' ? (bootConfirm = true) : act(b.fn, b.label)">{{ b.text }}</v-btn>
            <v-btn v-if="riskOf(i.id)" size="small" variant="text" :data-test="'risk-' + riskOf(i.id).id" @click="risk = riskOf(i.id)">What happens</v-btn>
          </div>
        </v-expansion-panel-text>
      </v-expansion-panel>
      <v-expansion-panel eager data-test="rebuild">
        <v-expansion-panel-title><v-icon size="small" class="mr-3">mdi-hammer-wrench</v-icon><b>If you had to rebuild</b></v-expansion-panel-title>
        <v-expansion-panel-text>
          <div v-if="plan" data-test="rebuild-steps">
            <div v-for="(st, i) in plan.steps" :key="i" class="text-body-2 mb-1">{{ i + 1 }}. {{ st }}</div>
            <div class="text-caption mt-1">Worked out {{ ago(plan.at, status && status.now) }}. Empty disks found: {{ plan.blank_disks.length }}.</div>
          </div>
          <div v-else class="text-body-2">Not worked out yet.</div>
          <v-btn size="small" variant="outlined" class="mt-3" :loading="busy === 'run_rebuild_plan'" data-test="plan-btn" @click="act('run_rebuild_plan', 'Rebuild plan')">Work it out now</v-btn>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>
    <v-alert v-if="bootNote" :type="bootNote.type" variant="tonal" density="compact" class="mb-4" data-test="boot-note"><v-progress-circular v-if="bootNote.busy" indeterminate size="16" width="2" class="mr-2" />{{ bootNote.text }}</v-alert>
    <RiskSheet :risk="risk" :tiles="tiles" :status="status" @close="risk = null" @go="risk = null; $emit('go', $event)" @changed="load" />

    <v-dialog v-model="bootConfirm" max-width="480">
      <v-card class="pa-4" data-test="boot-confirm">
        <h3 class="text-subtitle-1 mb-2">Boot the spare flash now?</h3>
        <div class="text-body-2">The NAS restarts from the spare flash, checks itself, and restarts again onto the main flash. It is unavailable for about 10 minutes and your apps stop and start twice. Stay near the NAS for the first test, in case it needs a power cycle.</div>
        <v-card-actions><v-spacer /><v-btn @click="bootConfirm = false">Cancel</v-btn><v-btn color="warning" data-test="boot-go" @click="bootConfirm = false; act('run_boot_test', 'Spare flash boot test')">Start the test</v-btn></v-card-actions>
      </v-card>
    </v-dialog>

  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import RiskSheet from './RiskSheet.vue';
import { readiness } from '../lib/readiness.js';
import { buildStrip } from '../lib/strip.js';
import { bootTestNote, watchBootTest } from '../lib/health.js';
import { fetchStatus, fetchSettings, runAction, doAction, ago } from '../status.js';
import { RISKS } from '../lib/risks.js';

defineEmits(['go']);
const status = ref(null); const error = ref(''); const busy = ref(''); const risk = ref(null);
const kitPw = ref(''); const kitNote = ref(null); const bootConfirm = ref(false);
const tiles = computed(() => buildStrip(status.value, { ready: 0, updatesOn: true }));
const ready = computed(() => readiness(status.value));
const readyColor = { ok: 'success', stale: 'info', untested: 'grey', problem: 'warning' };
const readyIcon = { ok: 'mdi-check-circle', stale: 'mdi-clock-alert-outline', untested: 'mdi-help-circle-outline', problem: 'mdi-alert-circle' };
const readyWord = { ok: 'Proven', stale: 'Check due', untested: 'Not fully proven yet', problem: 'There is a problem' };
const RISK_OF = { apps: 'app', disk: 'disk', pool: 'pool', flash: 'boot', config: 'config', offsite: 'all' };
const riskOf = (id) => RISKS.find((r) => r.id === RISK_OF[id]);
// the tests that prove each way back, run from its own row
function buttons(id) {
  const f = (status.value && status.value.features) || {};
  const b = (fn, label, text, test, color) => ({ fn, label, text, test, color });
  return ({
    config: [b('run_rehearsal', 'Restore rehearsal', 'Check settings restore now'), b('run_restore_verify', 'Restore test', 'Run restore test')],
    pool: [b('run_rehearsal_apps', 'App recovery rehearsal', 'Rehearse the next app now'), b('run_rehearsal_pool', 'New pool rehearsal', 'Rebuild a test pool now')],
    flash: f.second_flash ? [b('run_flash_compare', 'Spare flash check', 'Check the spare flash now', 'compare-btn'), b('run_boot_test', 'Spare flash boot test', 'Boot-test the spare flash now', 'boot-test-btn', 'warning')] : [],
    offsite: f.cloud === false ? [] : [b('run_rehearsal_cloud', 'Off-site rehearsal', 'Rehearse the off-site restore now')],
    bundle: [b('run_bundle_check', 'Flash bundle check', 'Test the off-site boot flash copy now', 'bundle-btn')],
  })[id] || [];
}
const rv = computed(() => status.value && status.value.restore_verify);
const bootNote = computed(() => bootTestNote(status.value));
const plan = computed(() => (status.value && status.value.rebuild && status.value.rebuild.plan) || null);
async function load() { try { status.value = await fetchStatus(); error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function act(fn, label) {
  busy.value = fn; try { await runAction(fn, label); } catch (e) { error.value = String(e.message || e); } setTimeout(() => { busy.value = ''; load(); }, 3000);
  if (fn === 'run_boot_test') watchBootTest(load);   // the first minute matters: show each step as it happens
}
async function checkKit() {
  busy.value = 'kit'; kitNote.value = null;
  try { const r = await doAction(await fetchSettings(), { type: 'verify_kit', password: kitPw.value }, 'Password check', 300000); kitNote.value = { ok: r.state === 'ok', text: r.message }; if (r.state === 'ok') kitPw.value = ''; }
  catch (e) { kitNote.value = { ok: false, text: String(e.message || e) }; }
  busy.value = ''; load();
}
let timer;
onMounted(() => { load(); timer = setInterval(load, 15000); });
onUnmounted(() => clearInterval(timer));
</script>
