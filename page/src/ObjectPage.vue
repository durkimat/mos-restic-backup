<template>
  <div :data-test="'object-' + kind">
    <div class="d-flex align-center mb-3" style="gap: 8px">
      <v-btn icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to Home" data-test="object-back" @click="$emit('back')" />
      <h3 class="text-h6">{{ TITLE[kind] }}</h3>
    </div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-3">{{ error }}</v-alert>
    <v-alert v-if="note" :type="note.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mb-3" closable @click:close="note = null">{{ note.text }}</v-alert>

    <!-- the backup places -->
    <template v-if="kind === 'places'">
      <p class="text-body-2 mb-3">Each backup is kept in more than one place. The local copy is quick to get back; the off-site copy survives a fire or theft.</p>
      <v-card v-for="d in places" :key="d.id" class="pa-4 mb-3" data-test="place">
        <div class="d-flex align-center flex-wrap mb-1" style="gap: 4px 8px"><v-icon>{{ d.role === 'local' ? 'mdi-database-outline' : 'mdi-cloud-outline' }}</v-icon><strong class="flex-grow-1">{{ d.name }}</strong>
          <v-chip size="x-small" variant="tonal" :color="CHIP[d.state].color">{{ CHIP[d.state].text }}</v-chip></div>
        <div class="text-body-2">{{ d.lastOk ? `Last good backup ${ago(d.lastOk, status.now)}.` : 'No backup has finished here yet.' }}<span v-if="d.stats && d.stats.snapshots">{{ ' ' }}{{ d.stats.snapshots }} restore points kept<span v-if="d.stats.size_bytes">, {{ fmtBytes(d.stats.size_bytes) }}</span>.</span></div>
        <div v-if="d.why" class="text-body-2 text-warning mt-1">{{ d.why }}</div>
        <div class="text-caption mt-1">{{ d.check && d.check.finished ? `Integrity check ${d.check.result === 'ok' ? 'passed' : 'FAILED'} ${ago(d.check.finished, status.now)}${d.check.read_percent ? ` (read ${d.check.read_percent}% of the data)` : ''}.` : 'Not checked for damage yet.' }}</div>
        <div class="d-flex flex-wrap mt-3" style="gap: 6px">
          <v-btn size="small" variant="tonal" prepend-icon="mdi-backup-restore" :data-test="'restore-from-' + d.id" @click="go('restore/files', d.id)">Restore files</v-btn>
          <v-btn size="small" variant="text" :loading="busy === 'q' + d.id" prepend-icon="mdi-shield-search" :data-test="'quick-' + d.id" @click="maint(d, { type: 'check', read_percent: 0 }, 'Quick check')">Quick check</v-btn>
          <v-btn size="small" variant="text" :append-icon="more[d.id] ? 'mdi-chevron-up' : 'mdi-chevron-down'" :aria-expanded="!!more[d.id]" :data-test="'maint-' + d.id" @click="more[d.id] = !more[d.id]">More upkeep</v-btn>
        </div>
        <div v-if="more[d.id]" class="d-flex flex-wrap mt-1" style="gap: 6px">
          <v-btn size="small" variant="text" :loading="busy === 'd' + d.id" @click="maint(d, { type: 'check', read_percent: 5 }, 'Deep check')">Deep check (reads 5%)</v-btn>
          <v-btn size="small" variant="text" @click="maint(d, { type: 'unlock' }, 'Unlocking')">Remove stale locks</v-btn>
          <v-btn size="small" variant="text" @click="maint(d, { type: 'refresh_stats' }, 'Refreshing')">Refresh size and count</v-btn>
        </div>
      </v-card>
      <div class="d-flex flex-wrap" style="gap: 8px"><v-btn color="primary" variant="flat" :loading="busy === 'run_backup'" prepend-icon="mdi-cloud-upload-outline" data-test="backup-now" @click="run('run_backup', 'Back up now')">Back up now</v-btn><v-btn variant="outlined" :loading="busy === 'run_backup_local'" @click="run('run_backup_local', 'Local copy only')">Local copy only</v-btn></div>
    </template>

    <!-- disks and pools -->
    <template v-else-if="kind === 'disks'">
      <p class="text-body-2 mb-3">Each disk is listed under the pool it belongs to. A mirrored pool keeps working if one of its disks fails.<span v-if="checked" class="text-caption d-block">Disks checked {{ checked }}; their health is read every 10 minutes.</span></p>
      <p v-if="!pools.length" class="text-body-2 mb-3" data-test="no-pools">No disk readings yet. They are taken every 10 minutes once the plugin is running.</p>
      <v-card v-for="p in pools" :key="p.key" class="pa-4 mb-3" data-test="pool">
        <div class="d-flex align-center flex-wrap mb-1" style="gap: 4px 8px"><v-icon>mdi-harddisk</v-icon><strong class="flex-grow-1">{{ p.name || p.label }}</strong>
          <v-chip size="x-small" variant="tonal" :color="DCHIP[p.level]">{{ p.chip }}</v-chip></div>
        <div v-if="p.name" class="text-body-2">{{ p.fitted }} of {{ p.total }} disks present, data kept as <b>{{ p.profile || p.type }}</b>.<span v-if="p.free != null">{{ ' ' }}{{ p.free }}% free.</span></div>
        <div v-for="d in p.disks" :key="d.dev" class="text-body-2 d-flex align-center mt-1" style="gap: 8px" data-test="disk-row"><v-icon size="small" :color="ROW[d.level || 'unknown'][1]" :aria-label="LEVEL[d.level || 'unknown']">{{ ROW[d.level || 'unknown'][0] }}</v-icon><span class="flex-grow-1">{{ d.dev.split('/').pop() }}<span class="text-caption d-block">{{ diskFacts(d) }}{{ d.role === 'parity' ? ' · parity' : '' }}</span></span><span class="text-caption text-right">{{ d.problem || LEVEL[d.level || 'unknown'] }}</span></div>
        <template v-if="p.name">
          <div class="text-caption mt-2">{{ p.errorsText }}</div>
          <div class="text-caption">{{ p.scrubText }}</div>
          <div v-if="p.scrubSchedule" class="text-caption" data-test="scrub-schedule">{{ p.scrubSchedule }}</div>
        </template>
      </v-card>
      <!-- until the first disk check of this version, the health results are not tied to a pool -->
      <v-card v-if="loose.length" class="pa-4 mb-3" data-test="smart">
        <strong class="mb-1 d-block">Disk health</strong>
        <div v-for="d in loose" :key="d.dev" class="text-body-2 d-flex align-center" style="gap: 8px"><v-icon size="small" :color="d.ok ? 'success' : 'warning'">{{ d.ok ? 'mdi-check-circle' : 'mdi-alert' }}</v-icon><span class="flex-grow-1">{{ d.model || d.dev }}</span><span class="text-caption">{{ d.ok ? 'healthy' : d.problem }}{{ d.temp_c != null ? ` · ${d.temp_c} °C` : '' }}</span></div>
      </v-card>
      <v-btn variant="outlined" prepend-icon="mdi-lifebuoy" data-test="to-recovery" @click="go('restore/recovery')">What a replacement would take</v-btn>
    </template>

    <!-- boot flashes -->
    <template v-else>
      <p class="text-body-2 mb-3">The NAS starts from a small USB flash. A spare copy is kept up to date, and an encrypted copy is kept off-site, so a dead flash is not a disaster.</p>
      <v-card class="pa-4 mb-3" data-test="flash-main">
        <div class="d-flex align-center mb-1" style="gap: 8px"><v-icon>mdi-usb-flash-drive-outline</v-icon><strong class="flex-grow-1">Main boot flash</strong><v-chip size="x-small" variant="tonal" :color="flash.boot && flash.boot.running_from_backup ? 'error' : 'success'">{{ flash.boot && flash.boot.running_from_backup ? 'The NAS started from the spare' : 'In use' }}</v-chip></div>
        <div class="text-body-2">Started from {{ (flash.boot && flash.boot.label) || 'unknown' }}.</div>
      </v-card>
      <v-card class="pa-4 mb-3" data-test="flash-spare">
        <div class="d-flex align-center mb-1" style="gap: 8px"><v-icon>mdi-content-copy</v-icon><strong class="flex-grow-1">Spare boot flash</strong><v-chip size="x-small" variant="tonal" :color="features.second_flash ? 'success' : undefined">{{ features.second_flash ? 'In use' : 'Not set up' }}</v-chip></div>
        <template v-if="features.second_flash">
          <div class="text-body-2">{{ flash.sync && flash.sync.finished ? `Updated ${ago(flash.sync.finished, status.now)}${flash.sync.result === 'ok' ? '' : ', but the last update FAILED'}.` : 'Not updated yet.' }}</div>
          <div class="text-caption">{{ flash.compare && flash.compare.finished ? `Compared file by file ${ago(flash.compare.finished, status.now)}: ${flash.compare.result === 'ok' ? `identical (${flash.compare.files} files)` : (flash.compare.problems || [])[0] || 'a difference was found'}.` : 'Not compared yet.' }}</div>
          <div class="d-flex flex-wrap mt-3" style="gap: 6px"><v-btn size="small" variant="tonal" :loading="busy === 'run_flash_sync'" @click="run('run_flash_sync', 'Boot flash sync')">Update it now</v-btn><v-btn size="small" variant="text" :loading="busy === 'run_flash_compare'" data-test="compare-now" @click="run('run_flash_compare', 'Spare flash check')">Compare it now</v-btn></div>
        </template>
        <div v-else class="text-body-2">A spare keeps the NAS startable if the main flash dies. Set one up under Settings, Boot flash.</div>
      </v-card>
      <v-card class="pa-4 mb-3" data-test="flash-copy">
        <div class="d-flex align-center mb-1" style="gap: 8px"><v-icon>mdi-cloud-lock-outline</v-icon><strong class="flex-grow-1">Off-site copy of the boot flash</strong><v-chip size="x-small" variant="tonal" :color="features.flash_bundle ? 'success' : undefined">{{ features.flash_bundle ? 'In use' : 'Not set up' }}</v-chip></div>
        <template v-if="features.flash_bundle">
          <div class="text-body-2">{{ flash.bundle && flash.bundle.finished ? `An encrypted copy was made ${ago(flash.bundle.finished, status.now)}${flash.bundle.bytes ? ` (${fmtBytes(flash.bundle.bytes)})` : ''}.` : 'No copy has been made yet.' }}</div>
          <div class="text-caption">{{ status.bundle_check && status.bundle_check.finished ? `Downloaded and unpacked as a test ${ago(status.bundle_check.finished, status.now)}: ${status.bundle_check.result === 'ok' ? 'it matched this NAS' : status.bundle_check.message}.` : 'Not downloaded and unpacked as a test yet.' }}</div>
          <div class="d-flex flex-wrap mt-3" style="gap: 6px"><v-btn size="small" variant="tonal" :loading="busy === 'run_flash_bundle'" @click="run('run_flash_bundle', 'Flash copy')">Make a copy now</v-btn><v-btn size="small" variant="text" :loading="busy === 'run_bundle_check'" data-test="bundle-check" @click="run('run_bundle_check', 'Flash copy check')">Test the copy now</v-btn></div>
        </template>
        <div v-else class="text-body-2">Not being kept. Turn it on under Settings, Boot flash.</div>
      </v-card>
      <v-card class="pa-4" data-test="flash-boot-test">
        <div class="d-flex align-center mb-1" style="gap: 8px"><v-icon>mdi-restart</v-icon><strong class="flex-grow-1">Weekly boot test</strong><v-chip size="x-small" variant="tonal" :color="features.boot_test ? 'success' : undefined">{{ features.boot_test ? 'In use' : 'Not scheduled' }}</v-chip></div>
        <div class="text-body-2">{{ status.boot_test && status.boot_test.finished ? `Last test ${status.boot_test.result === 'ok' ? 'passed' : 'FAILED'} ${ago(status.boot_test.finished, status.now)}. ${status.boot_test.message || ''}` : 'Starts the NAS from the spare flash once, checks it, and returns to the main flash by itself. It has not run yet.' }}</div>
        <v-btn v-if="features.second_flash" size="small" variant="outlined" class="mt-2" :disabled="!!status.boot_test_run" data-test="boot-now" @click="bootAsk = true">Boot-test the spare flash now</v-btn>
        <v-alert v-if="bootNote" :type="bootNote.type" variant="tonal" density="compact" class="mt-3" data-test="boot-note"><v-progress-circular v-if="bootNote.busy" indeterminate size="16" width="2" class="mr-2" />{{ bootNote.text }}</v-alert>
      </v-card>
      <v-dialog v-model="bootAsk" max-width="480"><v-card class="pa-4"><h3 class="text-subtitle-1 mb-2">Boot the spare flash now?</h3><div class="text-body-2">The NAS restarts from the spare flash, checks itself, and restarts again onto the main flash. It is unavailable for about 10 minutes and your apps stop and start twice. Stay near the NAS for the first test, in case it needs a power cycle.</div><v-card-actions><v-spacer /><v-btn @click="bootAsk = false">Cancel</v-btn><v-btn color="warning" data-test="boot-go" @click="bootAsk = false; run('run_boot_test', 'Spare flash boot test'); watchBootTest(load)">Start the test</v-btn></v-card-actions></v-card></v-dialog>
    </template>
  </div>
</template>

<script setup>
import { diskGroups, diskFacts, LEVEL } from './lib/disks.js';
import { ref, reactive, computed, onMounted, onUnmounted } from 'vue';
import { fetchStatus, fetchSettings, runAction, doAction, destinationRows, scrubInfo, ago, fmtBytes } from './status.js';
import { placeState } from './lib/strip.js';
import { bootTestNote, watchBootTest } from './lib/health.js';

const props = defineProps({ kind: { type: String, default: 'places' } });
const emit = defineEmits(['back', 'go']);
const go = (path, dest) => emit('go', { path, dest });
const TITLE = { places: 'Backups', disks: 'Disks and pools', flash: 'Boot flash' };
const CHIP = { ok: { text: 'Working', color: 'success' }, run: { text: 'Running now', color: 'primary' }, wait: { text: 'First run waiting', color: undefined }, note: { text: 'Note', color: 'info' }, warn: { text: 'Needs attention', color: 'warning' }, bad: { text: 'Problem', color: 'error' } };
const status = ref({}); const bootNote = computed(() => bootTestNote(status.value)); const error = ref(''); const busy = ref(''); const note = ref(null); const bootAsk = ref(false);
const flash = computed(() => status.value.flash || {}); const features = computed(() => status.value.features || {});
const more = reactive({});
const places = computed(() => destinationRows(status.value).map((d) => { const p = placeState(status.value, d.role); return { ...d, state: p && p.row.id === d.id ? p.state : (d.rec && d.rec.result === 'ok' ? 'ok' : 'wait'), why: p && p.row.id === d.id ? p.why : '' }; }));
const DCHIP = { ok: 'success', warn: 'warning', bad: 'error' };
const ROW = { ok: ['mdi-check-circle', 'success'], warn: ['mdi-alert', 'warning'], bad: ['mdi-close-octagon', 'error'], unknown: ['mdi-help-circle-outline', undefined] };
const pools = computed(() => {
  const sp = (status.value.snapshots && status.value.snapshots.summary && status.value.snapshots.summary.pools) || [];
  return diskGroups(status.value).map((p) => { const x = sp.find((q) => q.mount === p.path) || {}; const sc = x.scrub ? scrubInfo(x, status.value.now ? new Date(status.value.now).getTime() : Date.now()) : null;
    const chip = p.level === 'ok' ? (p.word === 'mirrored' ? 'Mirrored and complete' : p.word.replace(/^./, (c) => c.toUpperCase()) || 'Healthy') : p.level === 'warn' ? 'Check a disk' : 'Problem';
    return { ...p, chip, errorsText: x.device_errors > 0 ? `The disks report errors (${x.device_errors} counters are not zero).` : 'No disk errors reported.', scrubSchedule: sc && sc.scheduleText ? `MOS checks it: ${sc.scheduleText}` : '', scrubText: sc ? sc.text : 'No disk check (scrub) information yet.' }; });
});
const loose = computed(() => { const r = (status.value.readiness && status.value.readiness.disks) || {}; return r.all ? [] : r.smart || []; });
const checked = computed(() => { const t = status.value.readiness && status.value.readiness.disks && status.value.readiness.disks.checked; return t ? ago(t, status.value.now) : ''; });
async function load() { try { status.value = (await fetchStatus()) || {}; error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function run(fn, label) { busy.value = fn; try { await runAction(fn, label); note.value = { ok: true, text: `${label} started. The result appears here in a moment.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(() => { busy.value = ''; load(); }, 3000); }
async function maint(d, action, label) {
  busy.value = (action.read_percent === 0 ? 'q' : 'd') + d.id;
  try { const r = await doAction(await fetchSettings(), { ...action, dest: d.id }, `${label} ${d.name}`, 3600000); note.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; }
  busy.value = ''; load();
}
let timer; onMounted(() => { load(); timer = setInterval(load, 15000); }); onUnmounted(() => clearInterval(timer));
void props;
</script>
