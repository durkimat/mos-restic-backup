<template>
  <div data-test="object-media">
    <div class="d-flex align-center mb-3" style="gap: 8px">
      <h3 class="text-h6">Media library</h3>
      <v-chip v-if="enabled" size="small" variant="tonal">{{ MODES[mode].short }}</v-chip>
    </div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-3">{{ error }}</v-alert>
    <v-alert v-if="note" :type="note.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mb-3" closable @click:close="note = null">{{ note.text }}</v-alert>

    <v-card v-if="!enabled" class="pa-4 mb-3" data-test="media-off">
      <h4 class="mb-1">Let this plugin look after your media library</h4>
      <p class="text-body-2 mb-3">Your media is kept in a local folder on your disks and in the cloud, and joined into one library for Jellyfin. This plugin keeps the two in step, watches that every part is working, and shows you what is where.</p>
      <v-btn color="primary" variant="flat" :loading="busy === 'enable'" data-test="media-enable" @click="enable">Switch it on</v-btn>
      <div class="text-caption mt-2">It only reads at first. Nothing is copied until the nightly run or until you press Sync now.</div>
    </v-card>

    <template v-else>
      <v-alert v-if="deletes" type="warning" variant="tonal" class="mb-3" data-test="delete-warning">
        <strong>{{ deletes.count }} media files deleted in the last day</strong> <span class="text-caption">({{ fmt(deletes.bytes) }})</span>
        <ul class="gone my-1"><li v-for="x in deletes.examples" :key="x" class="path">{{ x }}</li></ul>
        <div class="text-body-2">Not you? Files still in the cloud come back with "Bring missing files down". Files deleted from both are in your cloud account's recycle bin.</div>
        <v-btn size="small" variant="outlined" class="mt-2" :loading="busy === 'ack'" data-test="delete-ack" @click="doSetup('media_ack_deletes', 'ack')">That was me</v-btn>
      </v-alert>

      <v-card class="pa-4 mb-3" data-test="media-watch">
        <div class="d-flex align-center mb-1" style="gap: 8px"><h4 class="flex-grow-1">Status</h4><span v-if="checked" class="text-caption">Checked {{ ago(checked, status.now) }}</span>
          <v-btn size="small" variant="text" :loading="busy === 'run_media_status'" data-test="watch-now" @click="run('run_media_status', 'Media status check')">Check now</v-btn></div>
        <div class="mrb-tiles compact">
          <div v-for="r in rows" :key="r.id" class="mrb-tile" :class="'lv-' + r.level" :data-test="'watch-' + r.id">
            <div class="tile-head"><span class="tile-label">{{ r.label }}</span><v-icon size="small" :color="LEVEL[r.level].color">{{ LEVEL[r.level].icon }}</v-icon></div>
            <div class="tile-main">{{ r.detail }}</div>
            <v-chip size="small" variant="tonal" :color="LEVEL[r.level].color" class="tile-chip">{{ LEVEL[r.level].text }}</v-chip>
          </div>
        </div>
        <v-select class="mt-3 limit" density="compact" variant="outlined" hide-details label="Warn me when this many files are deleted in a day" :items="limitItems" :model-value="limit" data-test="delete-limit" @update:model-value="setLimit" />
      </v-card>

      <v-card class="pa-4 mb-3" data-test="rescue-card">
        <h4 class="mb-1">When the cloud stops answering</h4>
        <v-alert v-if="held.length" type="warning" variant="tonal" density="compact" class="my-2" data-test="rescue-held">
          Paused: {{ held.join(', ') }}. They run again by themselves when the cloud is back.
          <div><v-btn size="small" variant="outlined" class="mt-2" :loading="busy === 'release'" data-test="rescue-release" @click="doSetup('media_release_apps', 'release')">Let them run now</v-btn></div>
        </v-alert>
        <v-radio-group :model-value="rescueMode" hide-details density="compact" @update:model-value="setRescue">
          <div v-for="(o, k) in RESCUE" :key="k" class="mb-2"><v-radio :value="k" :label="o.title" :data-test="'rescue-' + k" /><div class="text-caption ml-8">{{ o.text }}</div></div>
        </v-radio-group>
        <div v-if="rescueMode === 'auto' && apps.length" data-test="rescue-apps">
          <div class="text-body-2 mt-2">Pause these apps while cloud-only files are missing</div>
          <v-checkbox v-for="a in apps" :key="a.name" :model-value="holds(a.name)" :label="a.name" density="compact" hide-details :data-test="'hold-' + a.name" @update:model-value="setHold(a.name, $event)" />
          <div class="text-caption">Pause anything that manages the library, or it may treat cloud files as deleted. Players can usually carry on. Nothing is paused when the last check found no cloud-only files.</div>
        </div>
        <v-alert v-if="rescueMode === 'auto' && rescue && rescue.state === 'ok' && !rescue.can_restart" type="info" variant="tonal" density="compact" class="mt-2">The plugin could not record how rclone was started, so it can leave the cloud out of the pool but cannot restart it.</v-alert>
      </v-card>

      <v-card class="pa-4 mb-3" data-test="boot-card">
        <div class="d-flex align-center mb-1" style="gap: 8px"><h4>When the NAS starts</h4>
          <v-chip size="small" variant="tonal" :color="managed ? 'success' : undefined" data-test="boot-who">{{ managed ? 'This plugin starts it' : 'Not set up yet' }}</v-chip></div>
        <div class="mrb-tiles">
          <div v-for="(x, i) in BOOT_STEPS" :key="i" class="mrb-tile"><v-icon size="small" class="tile-icon">{{ x.icon }}</v-icon><div class="tile-main">{{ x.text }}</div></div>
        </div>
        <div v-if="managed && lastBoot" class="d-flex align-center mt-2" style="gap: 6px" data-test="boot-last"><v-icon size="small" :color="lastBoot.state === 'ok' ? 'success' : 'warning'">{{ lastBoot.state === 'ok' ? 'mdi-check-circle' : 'mdi-alert-circle-outline' }}</v-icon>
          <span class="text-body-2">Last start {{ ago(lastBoot.at, status.now) }}: {{ lastBoot.state === 'ok' ? `ready in ${lastBoot.seconds} seconds` : 'the cloud did not answer, so it was left to retry' }}</span></div>
        <v-btn v-if="!managed" size="small" color="primary" variant="tonal" class="mt-3" :loading="busy === 'boot'" data-test="boot-install" @click="bootAsk = 'install'">Set up startup…</v-btn>
        <v-btn v-else size="small" variant="outlined" class="mt-3" :loading="busy === 'boot'" data-test="boot-remove" @click="bootAsk = 'remove'">Remove…</v-btn>
      </v-card>

      <v-card class="pa-4 mb-3" data-test="mover-card">
        <JobRow v-if="mover.state === 'running' && mediaJob" :job="mediaJob" :quiet="jobs.quietSec.value.media || 0" :now="status.now || ''" data-test="mover-job" />
        <template v-else>
          <div class="d-flex align-center" style="gap: 8px"><v-icon :class="{ spin: mover.state === 'running' }" :color="MOVER_COLOR[mover.state]">{{ MOVER_ICON[mover.state] }}</v-icon><strong class="flex-grow-1" data-test="mover-title">{{ mover.title }}</strong></div>
          <div v-if="mover.detail && mover.state !== 'idle'" class="text-body-2 mt-1" data-test="mover-detail">{{ mover.detail }}</div>
        </template>
        <div v-if="mover.state !== 'running'" class="mrb-tiles compact mt-3" data-test="media-facts">
          <div v-for="r in factRows" :key="r.id" class="mrb-tile" :data-test="'fact-' + r.id">
            <div class="tile-head"><span class="tile-label">{{ r.label }}</span><v-icon v-if="r.icon" size="small" :color="r.color">{{ r.icon }}</v-icon></div>
            <div class="tile-main">{{ r.when }}</div><div v-if="r.what" class="text-caption">{{ r.what }}</div>
          </div>
        </div>
        <div class="d-flex flex-wrap mt-3" style="gap: 6px">
          <v-btn size="small" color="primary" variant="tonal" :loading="busy === 'run_media_sync'" :disabled="mover.state === 'running'" prepend-icon="mdi-cloud-upload-outline" data-test="media-sync" @click="run('run_media_sync', 'Media sync')">{{ mode === 'cloud_only' ? 'Move to the cloud now' : 'Sync now' }}</v-btn>
          <v-btn v-if="mode !== 'cloud_only'" size="small" variant="outlined" :loading="busy === 'run_media_pull'" :disabled="mover.state === 'running'" prepend-icon="mdi-cloud-download-outline" data-test="media-pull" @click="pullAsk = true">Bring missing files down…</v-btn>
          <v-btn size="small" variant="outlined" :loading="busy === 'run_media_check'" :disabled="mover.state === 'running'" prepend-icon="mdi-compare" data-test="media-check" @click="run('run_media_check', 'Media check')">Check both sides now</v-btn>
          <v-btn size="small" variant="text" :loading="busy === 'run_media_verify'" :disabled="mover.state === 'running'" prepend-icon="mdi-shield-check-outline" data-test="media-verify" @click="run('run_media_verify', 'Content check')">Compare contents too (slow)</v-btn>
        </div>
      </v-card>

      <v-card class="pa-4 mb-3">
        <h4 class="mb-2 d-flex align-center">How it is built
          <v-tooltip location="bottom" max-width="320"><template #activator="{ props }"><v-icon v-bind="props" size="small" class="ml-2" tabindex="0" aria-label="About this picture" data-test="built-info">mdi-information-outline</v-icon></template>Your apps see one library. Behind it are two folders: the local copy on your disks, which is looked at first, and the cloud folder. The mover keeps them in step.</v-tooltip></h4>
        <MediaStructure :status="status" />
      </v-card>

      <v-card class="pa-4 mb-3" data-test="media-folders">
        <h4 class="mb-2">What lives where</h4>
        <div v-if="!dirs.length" class="text-body-2">Not measured yet. Press "Check both sides now".</div>
        <v-table v-else density="compact" class="folders">
          <thead><tr><th>Folder</th><th class="text-right">Here</th><th class="text-right">Cloud</th><th class="text-center">Match</th></tr></thead>
          <tbody>
            <tr v-for="d in dirs" :key="d.name" data-test="media-folder">
              <td><strong>{{ d.name }}</strong></td>
              <td class="text-right">{{ d.local_files }} files<div class="text-caption">{{ fmt(d.local_bytes) }}</div></td>
              <td class="text-right">{{ d.cloud_files }} files<div class="text-caption">{{ fmt(d.cloud_bytes) }}</div></td>
              <td class="text-center"><v-icon v-if="!(d.only_cloud + d.only_local + (d.differ || 0))" size="small" color="success" aria-label="match">mdi-check-circle</v-icon>
                <span v-else class="text-caption diff" :data-test="'diff-' + d.name"><span v-if="d.only_local" class="text-warning">{{ d.only_local }} only here</span><span v-if="d.only_cloud" class="text-warning">{{ d.only_cloud }} only in the cloud</span><span v-if="d.differ" class="text-warning">{{ d.differ }} differ</span></span></td>
            </tr>
          </tbody>
          <tfoot><tr class="text-medium-emphasis"><td>Total</td><td class="text-right">{{ tot.lf }} files<div class="text-caption">{{ fmt(tot.lb) }}</div></td><td class="text-right">{{ tot.cf }} files<div class="text-caption">{{ fmt(tot.cb) }}</div></td><td></td></tr></tfoot>
        </v-table>
        <div v-if="check" class="text-caption mt-1">Compared {{ ago(check.finished, status.now) }}</div>
        <div v-if="extras.length" class="mt-3" data-test="media-extras"><div class="text-caption mb-1">Kept here only, not copied to the cloud</div>
          <v-table density="compact"><tbody><tr v-for="x in extras" :key="x.name"><td><v-icon size="x-small" class="mr-1">mdi-folder-outline</v-icon>{{ x.name }}</td><td class="text-right">{{ fmt(x.bytes) }}</td></tr></tbody></v-table></div>
      </v-card>

      <v-card class="pa-4 mb-3" data-test="media-mode">
        <h4 class="mb-1">What should the mover do?</h4>
        <v-radio-group :model-value="mode" hide-details density="compact" @update:model-value="setMode">
          <div v-for="(md, k) in MODES" :key="k" class="mb-2"><v-radio :value="k" :label="md.title" :data-test="'mode-' + k" /><div class="text-caption ml-8">{{ md.text }}</div></div>
        </v-radio-group>
        <div class="text-caption">Nothing here ever deletes a media file by itself, except "cloud only", which removes a local file only after its upload has been verified.</div>
      </v-card>
    </template>

    <v-card v-if="setup" class="pa-4 mb-3" data-test="media-setup">
      <div class="d-flex align-center mb-1" style="gap: 8px"><h4 class="flex-grow-1">Set-up checklist</h4><v-chip size="x-small" variant="tonal" :color="setup.ready ? 'success' : 'warning'">{{ setup.ready ? 'All in place' : 'Something is missing' }}</v-chip></div>
      <div v-for="st in setup.steps" :key="st.id" class="srow" :class="{ done: st.state === 'ok' }" :data-test="'step-' + st.id">
        <v-icon size="small" :color="st.state === 'ok' ? 'success' : 'warning'">{{ st.state === 'ok' ? 'mdi-check-circle' : 'mdi-alert-circle-outline' }}</v-icon>
        <div class="flex-grow-1"><b>{{ st.title }}</b><template v-if="st.state !== 'ok'"><div class="text-caption">{{ st.detail }}</div><div v-if="st.how" class="text-caption text-primary">{{ st.how }}</div></template></div>
        <v-btn v-if="st.state !== 'ok' && st.id === 'staging' && /Create the folders/.test(st.how)" size="x-small" variant="tonal" :loading="busy === 'mkdirs'" data-test="do-mkdirs" @click="doSetup('media_mkdirs', 'mkdirs')">Create the folders</v-btn>
        <v-btn v-if="st.state !== 'ok' && st.id === 'mover'" size="x-small" variant="tonal" :loading="busy === 'retire'" data-test="do-retire" @click="doSetup('media_retire_legacy', 'retire')">Switch off the old mover</v-btn>
      </div>
      <v-btn size="small" variant="text" class="mt-2" :loading="busy === 'run_media_plan'" data-test="plan-again" @click="run('run_media_plan', 'Media set-up check')">Check again</v-btn>
    </v-card>

    <v-dialog :model-value="!!bootAsk" max-width="560" @update:model-value="bootAsk = ''"><v-card v-if="bootAsk" class="pa-4" data-test="boot-dialog">
      <template v-if="bootAsk === 'install'"><h3 class="text-subtitle-1 mb-2">Let the plugin start the cloud and the media pool?</h3>
        <div class="text-body-2">The plugin adds a few lines to the startup script. Nothing changes until the next restart, so be around for the first one. The cloud must be connected now, so its start command can be recorded.</div>
        <template v-if="currentScript"><div class="text-body-2 mt-2"><strong>The script already has these lines.</strong> They keep running, after the plugin's. If they also mount the cloud or the pool, take those out so they do not start twice.</div>
          <pre class="script" data-test="boot-script">{{ currentScript }}</pre></template></template>
      <template v-else><h3 class="text-subtitle-1 mb-2">Stop the plugin starting the cloud and the media pool?</h3>
        <div class="text-body-2">Its lines are taken out of the startup script. Your own lines stay. From the next restart the cloud and the pool are no longer started by the plugin, so something else must start them.</div></template>
      <v-card-actions><v-spacer /><v-btn @click="bootAsk = ''">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="boot-go" @click="bootGo">{{ bootAsk === 'install' ? 'Set it up' : 'Remove' }}</v-btn></v-card-actions></v-card></v-dialog>

    <v-dialog v-model="pullAsk" max-width="480"><v-card class="pa-4"><h3 class="text-subtitle-1 mb-2">Bring missing files down?</h3>
      <div class="text-body-2">This copies every file that is only in the cloud to your local disks. It can be a lot of data and uses your internet connection, at the speed limit set under Settings. Nothing is deleted. It takes as long as it takes, and you can leave this page.</div>
      <v-card-actions><v-spacer /><v-btn @click="pullAsk = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="pull-go" @click="pullAsk = false; run('run_media_pull', 'Bring media down')">Start</v-btn></v-card-actions></v-card></v-dialog>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import MediaStructure from './panels/MediaStructure.vue';
import JobRow from './panels/JobRow.vue';
import { listJobs } from './lib/jobs.js';
import { useJobs } from './lib/useJobs.js';
import { fetchStatus, fetchSettings, saveSettings, runAction, doAction, ago } from './status.js';
import { MODES, moverState, fmtMediaBytes, watchRows, bigDelete, isPlayer } from './lib/media.js';
import { nextRuns } from './lib/schedule.js';

const status = ref({}); const error = ref(''); const note = ref(null); const busy = ref(''); const pullAsk = ref(false);
const fmt = fmtMediaBytes;
const enabled = computed(() => !!(status.value.features && status.value.features.media));
const mode = computed(() => (status.value.media && status.value.media.mode) || (status.value.features && status.value.features.media_mode) || 'keep_both');
const mover = computed(() => moverState(status.value));
const jobs = useJobs();
const mediaJob = computed(() => listJobs(status.value).find((j) => j.id === 'media'));
const check = computed(() => status.value.media && status.value.media.check);
const dirs = computed(() => Object.entries((check.value && check.value.dirs) || {}).map(([name, d]) => ({ name, ...d })));
const extras = computed(() => (status.value.media && status.value.media.extras) || []);
const setup = computed(() => (status.value.media && status.value.media.setup) || null);
const rows = computed(() => watchRows(status.value));
const deletes = computed(() => bigDelete(status.value));
const checked = computed(() => status.value.media && status.value.media.watch && status.value.media.watch.checked);
const LEVEL = { ok: { text: 'OK', color: 'success', icon: 'mdi-check-circle' }, note: { text: 'Note', color: 'info', icon: 'mdi-information-outline' }, warn: { text: 'Needs attention', color: 'warning', icon: 'mdi-alert-circle-outline' }, bad: { text: 'Problem', color: 'error', icon: 'mdi-alert-octagon' }, wait: { text: 'Waiting', color: undefined, icon: 'mdi-clock-outline' } };
const limit = computed(() => { const d = status.value.media && status.value.media.watch && status.value.media.watch.deletes; return picked.value ?? (d ? d.limit : 25); });
const picked = ref(null);
const limitItems = computed(() => [...new Set([0, 10, 25, 100, limit.value])].sort((a, b) => a - b).map((v) => ({ value: v, title: v ? `${v} files` : 'Never warn me' })));
async function setLimit(v) { try { await changeSettings((m) => { m.delete_warn_files = v; }); picked.value = v; note.value = { ok: true, text: 'Saved.' }; await runAction('run_media_status', 'Media status check'); } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(load, 3000); }
const RESCUE = {
  auto: { title: 'Fix it for me', text: 'Leaves the cloud out of the pool so local files keep working, restarts rclone, then adds it back. Expect a stall of a minute or two first.' },
  alert: { title: 'Just tell me', text: 'Sends an alert and changes nothing.' },
  off: { title: 'Do nothing', text: 'No minute-by-minute check.' },
};
const rescue = computed(() => (status.value.media && status.value.media.rescue) || null);
const held = computed(() => (rescue.value && rescue.value.held) || []);
const chosenMode = ref(null); const picks = ref({}); const oldList = ref(null);   // oldList: the fixed list earlier versions saved
const rescueMode = computed(() => chosenMode.value || (rescue.value && rescue.value.mode) || 'alert');
const apps = computed(() => (status.value.media && status.value.media.watch && status.value.media.watch.apps) || []);
const holds = (name) => (name in picks.value ? picks.value[name] : oldList.value ? oldList.value.includes(name) : !isPlayer(name));
async function setRescue(v) { try { await changeSettings((m) => { m.rescue_mode = v; }); chosenMode.value = v; note.value = { ok: true, text: `Saved: ${RESCUE[v].title}.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } }
async function setHold(name, on) {
  // an old fixed list is turned into per-app choices for the apps on screen
  const next = oldList.value ? Object.fromEntries(apps.value.map((a) => [a.name, holds(a.name)])) : { ...picks.value };
  next[name] = on;
  try { await changeSettings((m) => { m.rescue_apps = { ...m.rescue_apps, ...next }; delete m.rescue_hold; }); picks.value = next; oldList.value = null; note.value = { ok: true, text: 'Saved.' }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; }
}
async function loadChoices() { try { const m = (await fetchSettings()).media || {}; oldList.value = m.rescue_hold || null; picks.value = m.rescue_apps || {}; chosenMode.value = m.rescue_mode || null; } catch { /* the defaults are shown */ } }
const boot = computed(() => (status.value.media && status.value.media.boot) || {});
const managed = computed(() => !!boot.value.managed);
const lastBoot = computed(() => boot.value.last || null);
const currentScript = computed(() => boot.value.current || '');
const bootAsk = ref('');
const BOOT_STEPS = [
  { icon: 'mdi-harddisk', text: 'Waits for the disks, then starts the media pool: local files work at once' },
  { icon: 'mdi-cloud-outline', text: 'Connects the cloud and adds it, before apps start when it answers within a minute' },
  { icon: 'mdi-refresh', text: 'No answer: the NAS carries on, and the cloud is tried again every minute' },
];
function bootGo() { const what = bootAsk.value; bootAsk.value = ''; doSetup(`media_boot_${what}`, 'boot'); }
const MOVER_ICON = { running: 'mdi-sync', idle: 'mdi-check-circle', failed: 'mdi-alert-octagon', waiting: 'mdi-pause-circle-outline', off: 'mdi-minus-circle-outline' };
const MOVER_COLOR = { running: 'primary', idle: 'success', failed: 'error', waiting: undefined, off: undefined };
const nextWhen = computed(() => {
  const c = status.value.schedule && status.value.schedule.media_sync; if (!c || !enabled.value || mode.value === 'local_only') return '';
  const r = nextRuns(c, 1, new Date(status.value.now || Date.now())); return r.length ? r[0].toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' }) : '';
});
const tot = computed(() => dirs.value.reduce((t, d) => ({ lf: t.lf + (d.local_files || 0), lb: t.lb + (d.local_bytes || 0), cf: t.cf + (d.cloud_files || 0), cb: t.cb + (d.cloud_bytes || 0) }), { lf: 0, lb: 0, cf: 0, cb: 0 }));
// the last sync, the last check and the next run, as table rows
const factRows = computed(() => {
  const m = status.value.media || {}; const sy = m.sync; const ck = m.check; const now = status.value.now; const rows = [];
  if (sy && sy.finished) rows.push({ id: 'sync', label: 'Last sync', icon: sy.result === 'failed' ? 'mdi-alert-circle' : sy.result === 'paused' ? 'mdi-pause-circle-outline' : 'mdi-check-circle', color: sy.result === 'failed' ? 'warning' : sy.result === 'paused' ? undefined : 'success', when: ago(sy.finished, now), what: sy.result === 'failed' ? 'failed' : sy.result === 'paused' ? 'paused for the backup' : sy.result === 'skipped' ? 'not used' : `${sy.files || 0} new file${sy.files === 1 ? '' : 's'}` });
  else rows.push({ id: 'sync', label: 'Last sync', icon: 'mdi-minus-circle-outline', when: 'not yet', what: '' });
  if (ck && ck.finished) { const wait = !(ck.only_cloud || 0) && !(ck.differ || 0) && (ck.only_local || 0) > 0; rows.push({ id: 'check', label: 'Last check', icon: ck.result === 'ok' || wait ? 'mdi-check-circle' : 'mdi-alert-circle-outline', color: ck.result === 'ok' || wait ? 'success' : 'warning', when: ago(ck.finished, now), what: ck.result === 'ok' ? 'match' : wait ? `${ck.only_local} waiting to upload` : ck.result === 'failed' ? 'failed' : `${(ck.only_cloud || 0) + (ck.only_local || 0) + (ck.differ || 0)} differ` }); }
  else rows.push({ id: 'check', label: 'Last check', icon: 'mdi-minus-circle-outline', when: 'not yet', what: '' });
  if (nextWhen.value) rows.push({ id: 'next', label: 'Next sync', icon: 'mdi-clock-outline', when: nextWhen.value, what: '' });
  return rows;
});
async function load() { try { status.value = (await fetchStatus()) || {}; error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function run(fn, label) { busy.value = fn; try { await runAction(fn, label); note.value = { ok: true, text: `${label} started. Progress appears here.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(() => { busy.value = ''; load(); }, 3000); }
async function changeSettings(fn) { const s = await fetchSettings(); s.media = s.media || {}; fn(s.media); await saveSettings(s); }
async function enable() { busy.value = 'enable'; try { await changeSettings((m) => { m.enabled = true; }); note.value = { ok: true, text: 'Switched on. The status fills in within a few minutes.' }; await runAction('run_media_plan', 'Media set-up check'); } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; setTimeout(load, 3000); }
async function setMode(v) { try { await changeSettings((m) => { m.mode = v; }); note.value = { ok: true, text: `Saved: ${MODES[v].title}.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(load, 2500); }
async function doSetup(type, key) { busy.value = key; try { const r = await doAction(await fetchSettings(), { type }, 'Media set-up', 300000); note.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; load(); }
let timer; onMounted(() => { load(); loadChoices(); timer = setInterval(load, 10000); }); onUnmounted(() => { clearInterval(timer); jobs.stop(); });
</script>

<style scoped>
.facts th { font-weight: 500; text-align: left; width: 1%; white-space: nowrap; }
.facts, .folders { background: transparent; }
.diff span { display: block; }
.srow.done { padding: 4px 0; align-items: center; }
.srow { display: flex; align-items: flex-start; gap: 10px; padding: 8px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.path { word-break: break-all; }
.gone { padding-left: 18px; font-size: 12px; }
.limit { max-width: 360px; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
.script { max-height: 220px; overflow: auto; font-size: 11px; white-space: pre-wrap; word-break: break-all; }
</style>
