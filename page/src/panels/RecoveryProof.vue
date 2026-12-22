<template>
  <div data-test="recovery">
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">{{ error }}</v-alert>
    <!-- recovery readiness -->
    <h3 class="text-subtitle-1 mb-2">What has been proven</h3>
    <v-card class="pa-4 mb-4" data-test="readiness">
      <v-table density="compact" class="ready-table">
        <thead><tr><th colspan="2">If this fails <v-tooltip location="bottom" max-width="320"><template #activator="{ props }"><v-icon v-bind="props" size="x-small" tabindex="0" aria-label="About this table" data-test="ready-info">mdi-information-outline</v-icon></template>Has the way back been proven recently? A backup nobody has restored is only a hope.</v-tooltip></th><th class="text-right">Proven</th></tr></thead>
        <tbody>
          <tr v-for="i in ready" :key="i.id" :data-test="'ready-' + i.id">
            <td style="width: 1%"><v-icon :color="readyColor[i.state]" size="small">{{ readyIcon[i.state] }}</v-icon></td>
            <td><b>{{ i.title }}</b><div class="text-caption">{{ i.detail }}</div></td>
            <td class="text-right text-caption">{{ i.proven ? ago(i.proven, status && status.now) : readyWord[i.state] }}<div v-if="i.how" class="text-medium-emphasis">{{ i.how }}</div></td>
          </tr>
        </tbody>
      </v-table>
      <div class="d-flex flex-wrap mt-3" style="gap: 8px" data-test="rehearse-buttons">
        <v-btn size="small" variant="outlined" :loading="busy === 'run_rehearsal'" @click="act('run_rehearsal', 'Restore rehearsal')">Check settings restore now</v-btn>
        <v-btn size="small" variant="outlined" :loading="busy === 'run_rehearsal_apps'" @click="act('run_rehearsal_apps', 'App recovery rehearsal')">Rehearse the next app now</v-btn>
        <v-btn size="small" variant="outlined" :loading="busy === 'run_rehearsal_pool'" @click="act('run_rehearsal_pool', 'New pool rehearsal')">Rebuild a test pool now</v-btn>
        <template v-if="status && status.features && status.features.second_flash">
          <v-btn size="small" variant="outlined" :loading="busy === 'run_flash_compare'" @click="act('run_flash_compare', 'Spare flash check')" data-test="compare-btn">Check the spare flash now</v-btn>
          <v-btn size="small" variant="outlined" color="warning" :disabled="!!(status && status.boot_test_run)" @click="bootConfirm = true" data-test="boot-test-btn">Boot-test the spare flash now</v-btn>
        </template>
      </div>
      <v-alert v-if="bootNote" :type="bootNote.type" variant="tonal" density="compact" class="mt-3" data-test="boot-note"><v-progress-circular v-if="bootNote.busy" indeterminate size="16" width="2" class="mr-2" />{{ bootNote.text }}</v-alert>
    </v-card>

    <h3 class="text-subtitle-1 mb-2">If you had to rebuild</h3>
    <v-card class="pa-4 mb-4" data-test="rebuild">
      <div class="text-body-2 mb-3">What a rebuild would need from you today. After the disks are in place, restoring the apps and their data is automatic.</div>
      <div v-if="plan" data-test="rebuild-steps">
        <div v-for="(st, i) in plan.steps" :key="i" class="text-body-2 mb-1">{{ i + 1 }}. {{ st }}</div>
        <div class="text-caption text-medium-emphasis mt-1">Worked out {{ ago(plan.at, status && status.now) }}. Empty disks found: {{ plan.blank_disks.length }}.</div>
      </div>
      <div v-else class="text-body-2">Not worked out yet.</div>
      <div class="d-flex flex-wrap mt-3" style="gap: 8px">
        <v-btn size="small" variant="outlined" :loading="busy === 'run_rebuild_plan'" @click="act('run_rebuild_plan', 'Rebuild plan')" data-test="plan-btn">Work it out now</v-btn>
        <v-btn v-if="status && status.features && status.features.flash_bundle" size="small" variant="outlined" :loading="busy === 'run_bundle_check'" @click="act('run_bundle_check', 'Flash bundle check')" data-test="bundle-btn">Test the off-site boot flash copy now</v-btn>
      </div>
      <h4 class="text-subtitle-2 mt-4 mb-1">The password you keep outside the NAS</h4>
      <div class="text-caption mb-2">Everything off-site is encrypted with the backup password. Type the copy from your password manager to prove it opens the backups. It is checked and then forgotten; it is not stored.</div>
      <div class="d-flex align-center" style="gap: 8px; max-width: 520px">
        <v-text-field v-model="kitPw" type="password" density="compact" hide-details label="Password from your password manager" autocomplete="off" data-test="kit-input" />
        <v-btn size="small" color="primary" :disabled="!kitPw" :loading="busy === 'kit'" @click="checkKit" data-test="kit-btn">Check</v-btn>
      </div>
      <v-alert v-if="kitNote" :type="kitNote.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mt-2" data-test="kit-note">{{ kitNote.text }}</v-alert>
    </v-card>

    <v-card class="pa-4 mb-4" data-test="verify">
      <div class="d-flex align-center mb-1"><v-icon :color="levelColor[verifyLevel]" class="mr-2" size="small">mdi-circle</v-icon><strong>Restore test</strong></div>
      <div class="text-body-2">Proves the backup can really be restored: it restores a sample of files and compares them with the originals.</div>
      <div class="text-body-2 mt-1">Last result: <b>{{ res(status && status.restore_verify) }}</b><span v-if="rv && rv.finished">, {{ ago(rv.finished, status.now) }}</span><span v-if="rv && rv.identical != null"> ({{ rv.identical }} files identical)</span></div>
      <v-btn class="mt-3" size="small" variant="outlined" :loading="busy === 'run_restore_verify'" @click="act('run_restore_verify', 'Restore test')">Run restore test</v-btn>
    </v-card>

    <ProtectPath :status="status" :tiles="tiles" class="mb-4" @go="$emit('go', $event)" @risk="risk = $event" />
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
import ProtectPath from './ProtectPath.vue';
import RiskSheet from './RiskSheet.vue';
import { readiness } from '../lib/readiness.js';
import { buildStrip } from '../lib/strip.js';
import { bootTestNote, watchBootTest } from '../lib/health.js';
import { fetchStatus, fetchSettings, runAction, doAction, ago, levelColor } from '../status.js';

defineEmits(['go']);
const status = ref(null); const error = ref(''); const busy = ref(''); const risk = ref(null);
const kitPw = ref(''); const kitNote = ref(null); const bootConfirm = ref(false);
const tiles = computed(() => buildStrip(status.value, { ready: 0, updatesOn: true }));
const ready = computed(() => readiness(status.value));
const readyColor = { ok: 'success', stale: 'info', untested: 'grey', problem: 'warning' };
const readyIcon = { ok: 'mdi-check-circle', stale: 'mdi-clock-alert-outline', untested: 'mdi-help-circle-outline', problem: 'mdi-alert-circle' };
const readyWord = { ok: 'proven', stale: 'check due', untested: 'not proven yet', problem: 'problem' };
const rv = computed(() => status.value && status.value.restore_verify);
const verifyLevel = computed(() => (!rv.value || !rv.value.result ? 'none' : rv.value.result === 'ok' ? 'ok' : 'bad'));
const res = (o) => (o && o.result ? o.result : 'never run');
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
