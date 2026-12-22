<template>
  <div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">Could not read the backup status: {{ error }}</v-alert>

    <!-- overall health -->
    <v-card :color="heroColor" variant="tonal" class="pa-5 mb-4" data-test="hero">
      <div class="d-flex align-center flex-wrap" style="gap: 16px">
        <v-icon size="56">{{ heroIcon }}</v-icon>
        <div class="flex-grow-1">
          <div class="text-h5" data-test="hero-title">{{ heroTitle }}</div>
          <ReasonActions v-if="sum.items[0] && sum.items[0].level !== 'note'" :reason="sum.items[0]" @changed="load" @confirm-test="bootConfirm = true" />
          <div v-if="sum.testsNote && sum.level === 'ok'" class="text-body-2 mt-1" data-test="hero-tests"><v-icon size="x-small" class="mr-1">mdi-decagram-outline</v-icon>{{ sum.testsNote }}</div>
          <div v-for="t in sum.strips" :key="t" class="text-body-1 mt-1" data-test="hero-strip"><v-icon size="small" class="mr-1">mdi-sync</v-icon>{{ t }}</div>
          <JobRow v-for="j in homeJobs" :key="j.id" :job="j" :quiet="jobsState.quietSec.value[j.id] || 0" :now="(status && status.now) || ''" class="hero-job" />
          <div v-for="r in sum.items.filter((x, i) => i > 0 && x.level !== 'note')" :key="r.why" class="text-body-1 mt-1" data-test="hero-reason"><v-icon size="small" class="mr-1">mdi-circle-small</v-icon>{{ r.why }}<ReasonActions :reason="r" @changed="load" @confirm-test="bootConfirm = true" /></div>
          <div v-for="r in sum.items.filter((x) => x.level === 'note')" :key="r.why" class="text-body-2 mt-1 text-info" data-test="hero-note"><v-icon size="x-small" class="mr-1">mdi-information-slab-box</v-icon>{{ r.why }}<ReasonActions :reason="r" @changed="load" @confirm-test="bootConfirm = true" /></div>
          <div v-if="!sum.reasons.length && !sum.notes.length && !sum.strips.length && sum.level === 'ok'" class="text-body-1">Everything the plugin checks looks healthy.</div>
          <div class="d-flex flex-wrap mt-2" style="gap: 8px" data-test="hero-facts">
            <v-chip v-if="newest" size="small" variant="tonal" prepend-icon="mdi-history">Last backup {{ ago(newest, status && status.now) }}</v-chip>
            <v-chip v-if="next" size="small" variant="tonal" prepend-icon="mdi-clock-outline">Next backup {{ nextText }}</v-chip>
            <v-chip v-else-if="status && !status.enabled" size="small" variant="tonal" prepend-icon="mdi-pause-circle-outline">Automatic backups are off</v-chip>
          </div>
        </div>
        <div class="d-flex flex-column" style="gap: 8px">
          <v-btn color="primary" :loading="busy === 'run_backup'" :disabled="sum.running" prepend-icon="mdi-cloud-upload-outline" @click="act('run_backup', 'Restic backup')">Back up now</v-btn>
          <v-btn variant="text" size="small" :loading="busy === 'run_backup_local'" :disabled="sum.running" @click="act('run_backup_local', 'Restic local backup')">Local copy only</v-btn>
        </div>
      </div>
    </v-card>

    <UpdatesReady :u="u" @go="$emit('go', $event)" />
    <div class="d-flex align-center mb-2" style="gap: 8px"><v-spacer />
      <v-btn-toggle :model-value="view" mandatory density="compact" divided data-test="view-toggle" @update:model-value="setView">
        <v-btn value="map" size="small" prepend-icon="mdi-map-outline" data-test="view-map">Map</v-btn>
        <v-btn value="tiles" size="small" prepend-icon="mdi-view-grid-outline" data-test="view-tiles">Tiles</v-btn>
      </v-btn-toggle></div>
    <SystemMap v-if="view === 'map'" :tiles="tiles" :status="status" :apps="u.model.value.apps" :compact="xs" class="mb-4" @go="$emit('go', $event)" @app="$emit('go', { tab: 'apps', path: 'apps/' + encodeURIComponent($event) })" @hide="hideTile" />
    <StatusStrip v-else :tiles="tiles" :summary="stripLine" class="mb-4" @go="$emit('go', $event)" @hide="hideTile" />
    <ProtectPath :status="status" :tiles="tiles" class="mb-4" @go="$emit('go', $event)" @risk="risk = $event" />
    <RiskSheet :risk="risk" :tiles="tiles" :status="status" @close="risk = null" @go="risk = null; $emit('go', $event)" @changed="load" />

    <v-expansion-panels class="mb-4" data-test="details"><v-expansion-panel eager>
      <v-expansion-panel-title><v-icon class="mr-2">mdi-view-list-outline</v-icon>All the details</v-expansion-panel-title>
      <v-expansion-panel-text>
    <!-- recovery readiness -->
    <h3 class="text-subtitle-1 mb-2">Recovery readiness</h3>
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

    <v-dialog v-model="bootConfirm" max-width="480">
      <v-card class="pa-4" data-test="boot-confirm">
        <h3 class="text-subtitle-1 mb-2">Boot the spare flash now?</h3>
        <div class="text-body-2">The NAS restarts from the spare flash, checks itself, and restarts again onto the main flash. It is unavailable for about 10 minutes and your apps stop and start twice. Stay near the NAS for the first test, in case it needs a power cycle.</div>
        <v-card-actions><v-spacer /><v-btn @click="bootConfirm = false">Cancel</v-btn><v-btn color="warning" data-test="boot-go" @click="bootConfirm = false; act('run_boot_test', 'Spare flash boot test')">Start the test</v-btn></v-card-actions>
      </v-card>
    </v-dialog>

    <!-- one tile per place backups are kept -->
    <h3 class="text-subtitle-1 mb-2">Where your backups are kept</h3>
    <v-row>
      <v-col v-for="d in rows" :key="d.id" cols="12" md="6">
        <v-card class="pa-4 h-100" data-test="dest">
          <div class="d-flex align-center mb-2">
            <v-icon :color="levelColor[d.level]" class="mr-2" size="small">mdi-circle</v-icon>
            <strong class="mr-2">{{ d.name }}</strong>
            <v-chip size="x-small" variant="tonal">{{ d.role === 'local' ? 'in this NAS' : 'off-site' }}</v-chip>
            <v-spacer />
            <span class="text-caption">{{ levelWord[d.level] }}</span>
          </div>
          <div class="text-body-2 mb-2">{{ d.text }}</div>
          <div class="d-flex flex-wrap text-caption mb-2" style="gap: 4px 20px">
            <span>Restore points: <b>{{ d.stats ? d.stats.snapshots : '-' }}</b></span>
            <span>Space used: <b>{{ d.stats ? bytes(d.stats.size_bytes) : '-' }}</b></span>
            <span>Last backup added: <b>{{ d.rec && d.rec.bytes_added != null ? bytes(d.rec.bytes_added) : '-' }}</b></span>
            <span>Last check: <b>{{ d.check ? `${d.check.result === 'ok' ? 'OK' : 'FAILED'}, ${ago(d.check.finished, status.now)}` : 'not run' }}</b></span>
          </div>
          <div v-if="actionNote[d.id]" class="text-caption mb-2" :class="actionNote[d.id].ok ? 'text-success' : 'text-error'">{{ actionNote[d.id].text }}</div>
          <v-menu>
            <template #activator="{ props }"><v-btn v-bind="props" size="small" variant="outlined" prepend-icon="mdi-wrench-outline" :loading="busy === 'm' + d.id">Maintenance</v-btn></template>
            <v-list density="compact">
              <v-list-item title="Quick check" subtitle="Checks the structure (fast)" @click="maint(d, { type: 'check', read_percent: 0 }, 'Checking')" />
              <v-list-item title="Deep check (reads 5% of the data)" subtitle="Slower, catches damaged files" @click="maint(d, { type: 'check', read_percent: 5 }, 'Deep check')" />
              <v-list-item title="Remove stale locks" subtitle="Use when a backup says the repository is locked" @click="maint(d, { type: 'unlock' }, 'Unlocking')" />
              <v-list-item title="Refresh size and count" subtitle="Re-reads the repository" @click="maint(d, { type: 'refresh_stats' }, 'Refreshing')" />
            </v-list>
          </v-menu>
          <v-btn size="small" variant="text" class="ml-1" prepend-icon="mdi-backup-restore" @click="$emit('restore', d.id)">Restore from here</v-btn>
        </v-card>
      </v-col>
      <v-col v-if="!rows.length" cols="12"><v-alert type="info" variant="tonal">No backup location is set up yet. Open the Setup tab, step 1.</v-alert></v-col>
    </v-row>

    <!-- snapshots -->
    <h3 class="text-subtitle-1 mt-4 mb-2">Snapshots (instant undo)</h3>
    <v-card class="pa-4" data-test="snapshots">
      <div class="d-flex align-center mb-1">
        <v-icon :color="levelColor[snap.level]" class="mr-2" size="small">mdi-circle</v-icon><strong>{{ snap.title }}</strong>
        <v-spacer /><v-btn size="small" variant="text" append-icon="mdi-arrow-right" @click="$emit('snapshots')">Open</v-btn>
      </div>
      <div class="text-body-2">{{ snap.text }}</div>
      <ul v-if="snap.reasons.length" class="pl-4 text-body-2 mt-1"><li v-for="r in snap.reasons" :key="r">{{ r }}</li></ul>
      <div v-if="snap.rows.length" class="d-flex flex-wrap mt-2" style="gap: 4px 16px">
        <span v-for="r in snap.rows" :key="r.id" class="text-caption"><v-icon :color="levelColor[r.level]" size="x-small" class="mr-1">mdi-circle</v-icon>{{ r.name }}: {{ r.newest ? ago(r.newest, status.now) : 'none yet' }}</span>
      </div>
      <div v-for="p in snapPools" :key="p.mount" class="text-caption mt-1" data-test="scrub-line">
        <v-icon :color="levelColor[p.scrub.level]" size="x-small" class="mr-1">mdi-circle</v-icon>{{ p.mount }}: {{ p.scrub.text }}
      </div>
      <div v-if="fromSnap" class="text-caption mt-2">Last backup was copied from a snapshot, so no app had to be stopped.</div>
    </v-card>

    <!-- boot flash and restore test -->
    <h3 class="text-subtitle-1 mt-4 mb-2">Protecting the NAS itself</h3>
    <v-row>
      <v-col cols="12" md="4">
        <v-card class="pa-4 h-100" data-test="flash">
          <div class="d-flex align-center mb-1"><v-icon :color="levelColor[flashLevel]" class="mr-2" size="small">mdi-circle</v-icon><strong>Boot flash</strong></div>
          <div class="text-body-2">Running from <b>{{ flash.boot ? flash.boot.label : 'unknown' }}</b><span v-if="flash.boot && flash.boot.running_from_backup" class="text-error"> (the BACKUP flash)</span></div>
          <div class="text-body-2">Second flash: <b>{{ features.second_flash ? res(flash.sync) : 'not used' }}</b><span v-if="flash.sync && flash.sync.finished">, {{ ago(flash.sync.finished, status.now) }}</span></div>
          <div class="text-body-2">Rebuild bundle: <b>{{ features.flash_bundle ? res(flash.bundle) : 'off' }}</b><span v-if="flash.bundle && flash.bundle.finished">, {{ ago(flash.bundle.finished, status.now) }}</span></div>
          <div class="mt-3">
            <v-btn size="small" variant="outlined" class="mr-1" :loading="busy === 'run_flash_sync'" @click="act('run_flash_sync', 'Boot flash sync')">Sync flash</v-btn>
            <v-btn size="small" variant="outlined" :loading="busy === 'run_flash_bundle'" @click="act('run_flash_bundle', 'Flash bundle')">Build bundle</v-btn>
          </div>
        </v-card>
      </v-col>
      <v-col cols="12" md="4">
        <v-card class="pa-4 h-100" data-test="verify">
          <div class="d-flex align-center mb-1"><v-icon :color="levelColor[verifyLevel]" class="mr-2" size="small">mdi-circle</v-icon><strong>Restore test</strong></div>
          <div class="text-body-2">Proves the backup can really be restored: it restores a sample of files and compares them with the originals.</div>
          <div class="text-body-2 mt-1">Last result: <b>{{ res(status && status.restore_verify) }}</b><span v-if="rv && rv.finished">, {{ ago(rv.finished, status.now) }}</span><span v-if="rv && rv.identical != null"> ({{ rv.identical }} files identical)</span></div>
          <v-btn class="mt-3" size="small" variant="outlined" :loading="busy === 'run_restore_verify'" @click="act('run_restore_verify', 'Restore test')">Run restore test</v-btn>
        </v-card>
      </v-col>
      <v-col cols="12" md="4">
        <v-card class="pa-4 h-100" data-test="lastrestore">
          <div class="d-flex align-center mb-1"><v-icon color="grey" class="mr-2" size="small">mdi-circle</v-icon><strong>Last restore</strong></div>
          <div v-if="status && status.last_restore" class="text-body-2">{{ status.last_restore.files }} items restored into <code>{{ status.last_restore.target }}</code>, {{ ago(status.last_restore.finished, status.now) }}.</div>
          <div v-else class="text-body-2">Nothing has been restored from here yet. Use the Restore tab when you need something back.</div>
        </v-card>
      </v-col>
    </v-row>

      </v-expansion-panel-text>
    </v-expansion-panel></v-expansion-panels>
    <p class="text-caption mt-4">Status as of {{ time(status && status.now) }}.</p>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import { readiness } from './lib/readiness.js';
import ReasonActions from './panels/ReasonActions.vue';
import StatusStrip from './panels/StatusStrip.vue';
import JobRow from './panels/JobRow.vue';
import { listJobs } from './lib/jobs.js';
import { useJobs } from './lib/useJobs.js';
import SystemMap from './panels/SystemMap.vue';
import { useDisplay } from 'vuetify';
import UpdatesReady from './panels/UpdatesReady.vue';
import ProtectPath from './panels/ProtectPath.vue';
import RiskSheet from './panels/RiskSheet.vue';
import { useUpdates } from './lib/useUpdates.js';
import { buildStrip, stripSummary } from './lib/strip.js';
import { confidence, bootTestNote, watchBootTest } from './lib/health.js';
import { fetchStatus, fetchSettings, saveSettings, runAction, doAction, summarize, snapshotHealth, scrubInfo, destinationRows, nextBackup, ago, fmtTime, fmtBytes, levelColor, levelWord } from './status.js';

defineEmits(['restore', 'snapshots', 'go']);
const { xs } = useDisplay();
// the picture is the default everywhere (a phone gets a tall version of it); the choice is remembered on this device
const stored = (() => { try { return window.localStorage.getItem('mrb.homeView'); } catch (e) { return null; } })();
const choice = ref(stored === 'map' || stored === 'tiles' ? stored : '');
const view = computed(() => choice.value || 'map');
function setView(v) { choice.value = v; try { window.localStorage.setItem('mrb.homeView', v); } catch (e) { /* not remembered */ } }
const risk = ref(null);
const u = useUpdates();
const tiles = computed(() => buildStrip(status.value, { ready: u.model.value.ready, updatesOn: u.cfg.value ? !!(u.cfg.value.updates && u.cfg.value.updates.enabled) : true }));
async function hideTile(id) {
  try { const s = await fetchSettings(); s.ui = s.ui || {}; s.ui.hidden_safeguards = [...new Set([...(s.ui.hidden_safeguards || []), id])]; await saveSettings(s); } catch (e) { error.value = String(e.message || e); }
  load();
}
const stripLine = computed(() => stripSummary(tiles.value, status.value ? confidence(status.value) : null, status.value));
const kitPw = ref(''); const kitNote = ref(null); const bootConfirm = ref(false); const status = ref(null); const error = ref(''); const busy = ref(''); const actionNote = ref({});
const sum = computed(() => summarize(status.value));
const bootNote = computed(() => bootTestNote(status.value));
const jobsState = useJobs();
const homeJobs = computed(() => listJobs(status.value).filter((j) => j.page === 'home'));
const rows = computed(() => destinationRows(status.value));
const snap = computed(() => snapshotHealth(status.value));
const ready = computed(() => readiness(status.value));
const readyColor = { ok: 'success', stale: 'info', untested: 'grey', problem: 'warning' };
const readyIcon = { ok: 'mdi-check-circle', stale: 'mdi-clock-alert-outline', untested: 'mdi-help-circle-outline', problem: 'mdi-alert-circle' };
const readyWord = { ok: 'proven', stale: 'check due', untested: 'not proven yet', problem: 'problem' };
const snapPools = computed(() => ((status.value && status.value.snapshots && status.value.snapshots.summary && status.value.snapshots.summary.pools) || []).map((p) => ({ ...p, scrub: scrubInfo(p, status.value.now ? new Date(status.value.now).getTime() : Date.now()) })));
const fromSnap = computed(() => !!(status.value && status.value.backup && status.value.backup.snapshot_source && status.value.backup.snapshot_source.used));
const flash = computed(() => (status.value && status.value.flash) || {});
const features = computed(() => (status.value && status.value.features) || {});
const rv = computed(() => status.value && status.value.restore_verify);
const next = computed(() => nextBackup(status.value));
const newest = computed(() => rows.value.map((r) => r.lastOk).filter(Boolean).sort().pop());
const heroColor = computed(() => ({ ok: 'success', warn: 'warning', bad: 'error', none: status.value && sum.value.state === 'starting' ? 'info' : 'grey' }[sum.value.level]));
const heroIcon = computed(() => ({ protected: 'mdi-shield-check', attention: 'mdi-shield-alert', problem: 'mdi-shield-off', starting: 'mdi-shield-outline', unset: 'mdi-shield-plus-outline', unknown: 'mdi-shield-sync-outline' }[sum.value.state]));
const heroTitle = computed(() => sum.value.title);
const flashLevel = computed(() => {
  if (flash.value.boot && flash.value.boot.running_from_backup) return 'bad';
  if (!features.value.second_flash) return 'none';
  return flash.value.sync && flash.value.sync.result === 'ok' ? 'ok' : 'warn';
});
const verifyLevel = computed(() => (!rv.value || !rv.value.result ? 'none' : rv.value.result === 'ok' ? 'ok' : 'bad'));
const nextText = computed(() => {
  const d = next.value; if (!d) return '';
  const t = d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  const days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate())) / 864e5);
  return days === 0 ? `today at ${t}` : days === 1 ? `tomorrow at ${t}` : `${d.toLocaleDateString([], { weekday: 'long' })} at ${t}`;
});
const bytes = fmtBytes; const time = fmtTime;
const res = (o) => (o && o.result ? o.result : 'never run');
let timer;
const plan = computed(() => (status.value && status.value.rebuild && status.value.rebuild.plan) || null);
async function checkKit() {
  busy.value = 'kit'; kitNote.value = null;
  try { const r = await doAction(await fetchSettings(), { type: 'verify_kit', password: kitPw.value }, 'Password check', 300000); kitNote.value = { ok: r.state === 'ok', text: r.message }; if (r.state === 'ok') kitPw.value = ''; }
  catch (e) { kitNote.value = { ok: false, text: String(e.message || e) }; }
  busy.value = ''; load();
}
async function load() { try { status.value = await fetchStatus(); error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function act(fn, label) {
  busy.value = fn; try { await runAction(fn, label); } catch (e) { error.value = String(e.message || e); } setTimeout(() => { busy.value = ''; load(); }, 3000);
  if (fn === 'run_boot_test') watchBootTest(load);   // the first minute matters: show each step as it happens
}
async function maint(d, action, label) {
  busy.value = `m${d.id}`; actionNote.value = { ...actionNote.value, [d.id]: { ok: true, text: `${label}... this can take a while for off-site locations.` } };
  try {
    const r = await doAction(await fetchSettings(), { ...action, dest: d.id }, `${label} ${d.name}`, 3600000);
    actionNote.value = { ...actionNote.value, [d.id]: { ok: r.state === 'ok', text: r.message } };
  } catch (e) { actionNote.value = { ...actionNote.value, [d.id]: { ok: false, text: String(e.message || e) } }; }
  busy.value = ''; load();
}
onMounted(() => { load(); u.load(); timer = setInterval(load, 15000); });
onUnmounted(() => { clearInterval(timer); jobsState.stop(); });
</script>

<style scoped>
.row-item { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 4px 12px; padding: 8px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
</style>
