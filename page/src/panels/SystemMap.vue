<template>
  <div data-test="system-map">
    <div class="map" :class="{ phone: compact }" role="group" aria-label="A map of your NAS: its disks and apps, and where each thing is copied to" :data-test="compact ? 'map-svg-phone' : 'map-svg'">
      <div class="top" :class="{ many: size !== 'full' || groups.length > 2 }">
        <!-- the NAS itself: one upright tray per disk, grouped by pool, coloured by how that disk is -->
        <section class="nasbox" aria-label="Your NAS">
          <header class="hd"><v-icon size="20">mdi-nas</v-icon><strong class="flex-grow-1">Your NAS</strong><span v-if="checked" class="sub" :title="'What each disk reports is read every 10 minutes'">disks checked {{ checked }}</span></header>
          <div class="enclosure">
            <div v-for="g in groups" :key="g.key" class="pool" :class="g.level" :data-test="'map-pool-' + g.key">
              <div class="trays">
                <DriveTray v-for="d in shown(g)" :key="d.dev" :disk="d" :size="trayOf(g)" @click="openDisk(d, g)" />
                <DriveTray v-for="m in g.missing" :key="'m' + m" :size="trayOf(g)" />
              </div>
              <button v-if="size === 'summary' && g.fitted > shown(g).length" type="button" class="more item" :data-test="'map-all-' + g.key" @click="opened[g.key] = true">{{ counts(g) }} · show all</button>
              <button type="button" class="pname item" :title="poolTitle(g)" :aria-label="g.label + ', ' + poolTitle(g)" :data-test="'map-poolname-' + g.key" @click="$emit('go', { tab: 'home', path: 'home/disks' })">
                <strong>{{ g.label }}</strong>
                <span class="health" :class="'is-' + g.level"><v-icon size="15">{{ g.level === 'ok' ? 'mdi-check-circle' : 'mdi-alert' }}</v-icon>{{ g.word }}<template v-if="g.free != null && g.showFree">{{ g.word ? ' · ' : '' }}{{ g.free }}% free</template></span>
                <span v-if="g.scrub && g.word !== g.scrub.text" class="sub">{{ g.scrub.text }}</span>
                <span class="mrb-sr">{{ g.fitted }}/{{ g.total }} disks</span>
              </button>
            </div>
          </div>
          <div class="feet" aria-hidden="true"><i /><i /></div>
          <!-- the rest of the machine -->
          <div v-if="vitals.length" class="vitals">
            <button v-for="v in vitals" :key="v.id" type="button" class="vital item" :class="[v.badge && 'v-' + v.badge, { off: !v.use }]" :title="v.label" :data-test="'map-vital-' + v.id" @click="sheet = v"><v-icon size="16">{{ v.icon }}</v-icon><span>{{ v.use ? v.sum : v.offText }}</span><v-icon v-if="v.badge === 'warn' || v.badge === 'bad'" size="15" :aria-label="BADGE[v.badge].text">mdi-alert</v-icon></button>
          </div>
        </section>

        <section class="appsbox" aria-label="Your apps">
          <header class="hd"><v-icon size="20">mdi-apps</v-icon><strong class="flex-grow-1">Apps ({{ apps.length }})</strong><span class="sub">{{ upCount ? upCount + ' update' + (upCount === 1 ? '' : 's') + ' ready' : 'all up to date' }}</span></header>
          <div class="apps">
            <button v-for="a in shownApps" :key="a.name" type="button" class="app item" :aria-label="a.name + (a.update.available ? ', update available' : '')" :data-test="'map-app-' + a.name" @click="$emit('app', a.name)">
              <span class="nm">{{ a.name }}</span><span v-if="a.update.available" class="dot bd-note" title="Update available">↑</span><span v-else-if="a.attention" class="dot bd-warn" title="Needs attention">!</span>
            </button>
            <button v-if="apps.length > shownApps.length" type="button" class="app item" data-test="map-apps-more" @click="$emit('go', { tab: 'apps' })"><span class="nm sub">+ {{ apps.length - shownApps.length }} more</span></button>
          </div>
        </section>
      </div>

      <!-- where each thing is kept: live, a copy at home, a copy off-site -->
      <div class="flows">
        <template v-if="!compact"><div class="col-h">Live on the NAS</div><div /><div class="col-h">Copy at home</div><div /><div class="col-h"><v-icon size="18">mdi-cloud-outline</v-icon> Copy off-site, in the cloud</div></template>
        <div v-for="lane in lanes" :key="lane.id" class="lane">
          <h4 v-if="compact" class="lane-h">{{ lane.title }}</h4>
          <template v-for="(n, k) in lane.nodes" :key="k">
            <button v-if="n.line" type="button" class="line" :class="[n.cls, { span: n.span }]" :data-test="n.test" :title="'Change how often this runs'" @click="$emit('go', { tab: 'settings', path: 'settings/schedule' })"><span>{{ n.label }}</span></button>
            <div v-else class="stack">
              <div class="node" :class="[n.badge && 'b-' + n.badge, { off: n.off, cloud: n.cloud }]">
                <button type="button" class="main" :title="n.hover" :data-test="n.test" @click="$emit('go', n.link)">
                  <v-icon class="ic" size="24">{{ n.icon }}</v-icon>
                  <span class="body"><strong>{{ n.title }}</strong><span v-if="n.state" class="state">{{ n.state }}</span><span v-if="n.proof" class="proof" :class="'p-' + n.proof.mark" :data-test="n.test + '-proof'"><v-icon size="14">{{ PROOF[n.proof.mark] }}</v-icon>{{ n.proof.text }}</span></span>
                </button>
                <span class="side">
                  <v-icon v-if="n.badge && n.badge !== 'note'" class="mk" size="18" :color="BADGE[n.badge].color" :title="BADGE[n.badge].text" :aria-label="BADGE[n.badge].text">{{ n.badge === 'ok' ? 'mdi-check-circle' : BADGE[n.badge].icon }}</v-icon>
                  <button type="button" class="info" :aria-label="'About ' + n.title" :data-test="n.test + '-info'" @click="sheet = n.info"><v-icon size="18">mdi-information-outline</v-icon></button>
                </span>
              </div>
              <button v-for="x in n.extras || []" :key="x.test" type="button" class="extra item" :class="[x.level && 'x-' + x.level, { off: x.off }]" :data-test="x.test" @click="x.sheet ? (sheet = x.sheet) : $emit('go', x.link)"><v-icon size="15">{{ x.icon }}</v-icon><span>{{ x.text }}</span></button>
            </div>
          </template>
        </div>
      </div>
    </div>

    <TileSheet :tile="sheet" @close="sheet = null" @go="go" @hide="$emit('hide', $event)" />
    <v-btn size="x-small" variant="text" class="mt-2" prepend-icon="mdi-format-list-bulleted" data-test="map-list-btn" @click="list = !list">{{ list ? 'Hide the list' : 'Show the map as a list' }}</v-btn>
    <ul v-if="list" class="pl-5 text-body-2" data-test="map-list"><li v-for="t in tiles" :key="t.id">{{ t.label }}: {{ t.use ? (BADGE[t.badge] || {}).text || t.sum : t.offText || (t.id === 'boot' ? 'not scheduled' : 'not in use') }}</li><li v-for="p in groups" :key="p.key">{{ p.label }}: {{ p.fitted }} of {{ p.total }} disks, {{ p.level === 'ok' ? p.word : 'problem: ' + p.word }}</li></ul>
  </div>
</template>

<script setup>
import { ref, reactive, computed } from 'vue';
import TileSheet from './TileSheet.vue';
import DriveTray from './DriveTray.vue';
import { diskGroups, scale, nice, diskFacts, LEVEL } from '../lib/disks.js';
import { BADGE } from '../lib/badges.js';
import { ago } from '../status.js';
import { fmtMediaBytes } from '../lib/media.js';

const props = defineProps({ tiles: Array, status: Object, apps: { type: Array, default: () => [] }, compact: Boolean });
const emit = defineEmits(['go', 'app', 'hide']);
const sheet = ref(null); const list = ref(false);
const PROOF = { seal: 'mdi-check-decagram', half: 'mdi-circle-half-full', dashed: 'mdi-decagram-outline', fail: 'mdi-alert-decagram' };
const vitals = computed(() => ['heat', 'network', 'ups'].map((id) => (props.tiles || []).find((t) => t.id === id)).filter((t) => t && (t.use || t.id === 'ups') && (props.status && props.status.health)));
const tile = (id) => (props.tiles || []).find((t) => t.id === id) || { use: false, badge: null, lines: [], tested: 'none', sum: '' };
const spare = computed(() => tile('spare')); const boot = computed(() => tile('boot')); const local = computed(() => tile('local'));
const offsite = computed(() => tile('offsite')); const flashcopy = computed(() => tile('flashcopy')); const media = computed(() => tile('media'));
const shownApps = computed(() => props.apps.slice(0, 11));
const upCount = computed(() => props.apps.filter((a) => a.update.available).length);
const groups = computed(() => diskGroups(props.status));
const size = computed(() => scale(groups.value));
const opened = reactive({});
// in the summary only the disks that need looking at are drawn, until the pool is opened
const shown = (g) => (size.value !== 'summary' || opened[g.key] ? g.disks : g.disks.filter((d) => d.level !== 'ok'));
const trayOf = () => (size.value === 'full' ? 'full' : 'mini');
const counts = (g) => ['ok', 'warn', 'bad', 'unknown'].map((l) => { const n = g.disks.filter((d) => d.level === l).length; return n ? `${n} ${{ ok: 'healthy', warn: 'to watch', bad: 'failing', unknown: 'unknown' }[l]}` : ''; }).filter(Boolean).join(', ');
const poolTitle = (g) => [g.profile, `${g.fitted} of ${g.total} disks`, g.word, g.free != null ? `${g.free}% free` : ''].filter(Boolean).join(' · ');
const checked = computed(() => { const t = props.status && props.status.readiness && props.status.readiness.disks && props.status.readiness.disks.checked; return t ? ago(t, props.status.now) : ''; });
function openDisk(d, g) {
  sheet.value = { id: 'disk', icon: 'mdi-harddisk', label: `${d.dev.split('/').pop()} in ${g.label}`, use: true, badge: { ok: 'ok', warn: 'warn', bad: 'bad' }[d.level] || null,
    lines: [diskFacts(d), d.serial ? `Serial number ${d.serial}` : '', d.role === 'parity' ? 'A parity disk: it holds what is needed to rebuild a failed one.' : '', d.problem || LEVEL[d.level || 'unknown']].filter(Boolean), link: { tab: 'home', path: 'home/disks' } };
}
const pools = computed(() => groups.value.filter((g) => g.name).map((g) => ({ name: g.name, mount: g.path })));
// which pool holds the apps' data, and which holds the local backup copy (from the folders they are in)
const under = (path, mount) => !!path && (path === mount || path.startsWith(`${mount}/`));
const appsPool = computed(() => {
  const pol = (props.status && props.status.snapshots && props.status.snapshots.summary && props.status.snapshots.summary.policies) || [];
  const i = pools.value.findIndex((p) => pol.some((x) => under(x.path, p.mount))); return i < 0 ? null : { i };
});
const backupPool = computed(() => {
  const d = ((props.status && props.status.destinations) || []).find((x) => x.role === 'local' && x.path);
  const i = d ? pools.value.findIndex((p) => under(d.path, p.mount)) : -1;
  return i >= 0 ? { i } : (pools.value.length > 1 ? { i: pools.value.length - 1 } : null);
});
const mediaPool = computed(() => {
  if (!media.value.use) return null;
  const path = (props.status && props.status.media && props.status.media.health && props.status.media.health.staging && props.status.media.health.staging.path) || '';
  const i = pools.value.findIndex((p) => under(path, p.mount)); return i >= 0 ? { i } : (pools.value.length ? { i: pools.value.length - 1 } : null);
});
const backupFacts = computed(() => {
  const r = props.status && props.status.backup && props.status.backup.destinations; const l = r && Object.entries(r).find(([id]) => ((props.status.destinations || []).find((d) => d.id === id) || {}).role === 'local');
  const st = l && l[1].stats; return st && st.size_bytes ? `${fmtMediaBytes(st.size_bytes)} · ${st.snapshots} points` : '';
});
// how often a copy runs, in a word, from its schedule
const every = (key) => {
  const f = String((props.status && props.status.schedule && props.status.schedule[key]) || '').split(/\s+/);
  if (f.length !== 5) return '';
  if (f[2] !== '*') return 'monthly';
  if (f[4] !== '*') return 'weekly';
  return /^\d+$/.test(f[1]) ? (+f[1] < 7 ? 'nightly' : 'daily') : 'hourly';
};
// a connector carries the state of the copy it leads to: solid = last copy fine, moving = copying now, broken = failed
const cls = (t) => (t.use ? t.badge || 'wait' : 'off');
const word = (t, label) => (!t.use ? 'not set up' : t.badge === 'run' ? 'copying now' : t.badge === 'bad' || t.badge === 'warn' ? 'check this' : label);
const onPool = (p) => (p && pools.value[p.i] ? `On ${nice(pools.value[p.i].name)}` : '');
// every box opens the page where that thing is set up; its (i) button holds the detail that is not written on it
const PAGE = { sources: { tab: 'settings', path: 'settings/sources' }, places: { tab: 'settings', path: 'settings/places' }, media: { tab: 'media', path: 'media' }, flash: { tab: 'home', path: 'home/flash' }, flashSet: { tab: 'settings', path: 'settings/flash' } };
const node = (o) => ({ ...o, hover: [o.title, o.state, o.more].filter(Boolean).join(' · ') });
// a place a copy can be: in use (with its state) or not set up
const place = (t, id, o) => node({ ...o, badge: t.use ? t.badge : null, state: t.use ? t.sum || (t.badge && BADGE[t.badge].text) : 'Not set up', more: t.use ? o.more : '', off: !t.use,
  info: { ...tile(id), id, lines: [o.more, ...(tile(id).lines || [])].filter(Boolean), link: tile(id).link || o.link } });
const about = (o) => ({ id: o.test, icon: o.icon, label: o.title, use: true, badge: o.badge || null, lines: o.lines, link: o.link });
const fromMain = computed(() => !!(props.status && props.status.flash && props.status.flash.boot && props.status.flash.boot.running_from_backup));
const bootText = computed(() => {
  if (boot.value.use) return `Boot test: ${BADGE[boot.value.badge || 'wait'].text.toLowerCase()}`;
  const t = props.status && props.status.boot_test;
  return t && t.result === 'ok' ? `Boot test passed ${ago(t.finished, props.status.now)}, not scheduled` : 'Boot test: not scheduled';
});
// has this copy ever been read back? A copy that was only written has not proved anything yet
const proofOf = (t, words) => (t.use && t.tested && t.tested !== 'none' ? { mark: t.tested, text: words[t.tested] } : null);
const RESTORE = { seal: 'Restore tested', half: 'Partly restore tested', dashed: 'Not restore tested yet', fail: 'Test restore failed' };
const MATCH = { seal: 'Checked against the main', half: 'Partly checked', dashed: 'Not checked yet', fail: 'Check failed' };
const extra = (id, o) => { const t = tile(id); if (!(props.tiles || []).some((x) => x.id === id)) return null; return { test: 'map-' + id, icon: t.icon, off: !t.use, level: t.use && (t.badge === 'warn' || t.badge === 'bad') ? t.badge : '', link: t.link, ...o(t) }; };
const spaceOf = (name) => (name || '').split(':')[0];
const spaceExtra = (test, remote) => {
  const c = (tile('cloud').clouds || []).find((x) => x.remote === remote); if (!c) return null;
  const level = c.used_percent >= 95 ? 'bad' : c.used_percent >= 80 || c.state === 'unreachable' ? 'warn' : '';
  return { test, icon: 'mdi-cloud-percent-outline', level, sheet: tile('cloud'), text: c.state === 'ok' ? `${fmtMediaBytes(c.free)} free (${c.used_percent}% used)` : c.state === 'unsupported' ? 'Space left is not reported' : 'Cloud did not answer' };
};
const lanes = computed(() => {
  const offRemote = spaceOf((((props.status && props.status.destinations) || []).find((d) => d.role === 'offsite') || {}).remote);
  const mediaRemote = spaceOf(props.status && props.status.features && props.status.features.media_remote);
  const liveExtras = [
    extra('undo', (t) => ({ text: t.use ? `Undo points: ${t.sum.toLowerCase()}` : 'Undo points are off' })),
    extra('testrestores', (t) => ({ text: t.use ? `Test restores: ${t.sum.toLowerCase()}` : 'Test restores are off' })),
  ].filter(Boolean);
  const offExtras = [spaceExtra('map-space', offRemote), offsite.value.use ? extra('kit', (t) => ({ text: t.sum, off: false, link: t.link })) : null].filter(Boolean);
  const live = { icon: 'mdi-database-outline', title: "Apps' data and NAS settings", state: onPool(appsPool.value), more: `${props.apps.length} apps`, test: 'map-live', link: PAGE.sources };
  const apps = { id: 'apps', title: 'Apps and settings', nodes: [
    { ...node({ ...live, info: about({ ...live, lines: [`${props.apps.length} apps and the NAS settings live here, ${onPool(appsPool.value).toLowerCase() || 'on this NAS'}.`, 'This is what the backups copy.'] }) }), extras: liveExtras },
    { line: true, cls: cls(local.value), label: word(local.value, every('backup')), test: local.value.use ? 'line-local' : undefined },
    place(local.value, 'local', { proof: proofOf(local.value, RESTORE), icon: 'mdi-harddisk', title: 'Backup copy', more: [onPool(backupPool.value), backupFacts.value].filter(Boolean).join(' · '), test: 'map-local', link: PAGE.places }),
    { line: true, cls: cls(offsite.value), label: word(offsite.value, every('backup')), test: offsite.value.use ? 'line-offsite' : undefined },
    { ...place(offsite.value, 'offsite', { proof: proofOf(offsite.value, RESTORE), icon: 'mdi-cloud-outline', cloud: true, title: 'Off-site backup', more: 'Encrypted', test: 'map-offsite', link: PAGE.places }), extras: offExtras },
  ] };
  const m = media.value;
  const mediaInfo = { ...tile('media'), id: 'media', link: PAGE.media };
  const here = [m.hereSum, onPool(mediaPool.value)].filter(Boolean).join(' · ');
  const lib = { id: 'media', title: 'Media', nodes: m.use ? [
    node({ icon: 'mdi-movie-open-outline', title: 'Media library', state: m.sum, more: here, badge: m.badge, test: 'map-media', link: PAGE.media, info: { ...mediaInfo, lines: [here, ...(mediaInfo.lines || [])].filter(Boolean) } }),
    { line: true, span: true, cls: cls(m), label: word(m, `straight to the cloud${every('media_sync') ? `, ${every('media_sync')}` : ''}`), test: 'line-media' },
    { ...node({ icon: 'mdi-cloud-outline', cloud: true, title: 'Media in the cloud', state: m.cloudSum, proof: proofOf(m, { seal: 'Copies compared', half: 'Partly compared', dashed: 'Not compared yet', fail: 'Comparison failed' }), test: 'map-media-cloud', link: PAGE.media, info: mediaInfo }), extras: [spaceExtra('map-media-space', mediaRemote)].filter(Boolean) },
  ] : [node({ icon: 'mdi-movie-open-outline', title: 'Media library', state: 'Not managed here yet', off: true, test: 'map-media-off', link: PAGE.media, info: mediaInfo })] };
  const sp = spare.value; const fc = flashcopy.value;
  const main = { icon: 'mdi-usb-flash-drive-outline', title: 'Boot flash', state: fromMain.value ? 'NOT in use' : 'The NAS starts from it', badge: fromMain.value ? 'bad' : 'ok', test: 'map-flash-main', link: PAGE.flash };
  const flash = { id: 'flash', title: 'Boot flash', nodes: [
    node({ ...main, info: about({ ...main, lines: [fromMain.value ? 'The NAS is running from the spare: the main USB stick did not start it.' : 'The USB stick “MOS” holds the system and its settings, and the NAS starts from it.'] }) }),
    { line: true, cls: cls(sp), label: word(sp, every('flash_sync')), test: sp.use ? 'line-spare' : undefined },
    { ...place(sp, 'spare', { proof: proofOf(sp, MATCH), icon: 'mdi-usb-flash-drive-outline', title: 'Spare boot flash', more: fromMain.value ? 'The NAS is running from this one' : sp.badge === 'ok' ? 'Ready to take over' : 'May be out of date', test: sp.use ? 'map-flash-spare' : 'map-flash-spare-off', link: PAGE.flashSet }), extras: [{ test: boot.value.use ? 'map-boot' : 'map-boot-off', icon: 'mdi-restart', off: !boot.value.use, text: bootText.value, link: PAGE.flashSet }] },
    { line: true, cls: cls(fc), label: word(fc, every('flash_bundle')), test: fc.use ? 'line-flash' : undefined },
    place(fc, 'flashcopy', { proof: proofOf(fc, RESTORE), icon: 'mdi-cloud-lock-outline', cloud: true, title: 'Boot flash copy', more: 'Encrypted', test: 'map-flashcopy', link: PAGE.flashSet }),
  ] };
  return [apps, lib, flash];
});
function go(l) { sheet.value = null; emit('go', l); }
</script>

<style scoped>
.map { display: flex; flex-direction: column; gap: 20px; }
button { font: inherit; color: inherit; background: none; text-align: left; cursor: pointer; }
.sub { font-size: 12.5px; opacity: 0.78; }
.hd { display: flex; align-items: center; gap: 8px; margin-bottom: 10px; font-size: 15px; }
.item:hover, .item:focus-visible { border-color: rgb(var(--v-theme-primary)) !important; outline: none; }
.item:focus-visible { box-shadow: 0 0 0 2px rgb(var(--v-theme-primary)); }

.top { display: grid; grid-template-columns: auto minmax(0, 1fr); gap: 24px; align-items: stretch; }
.top.many { grid-template-columns: minmax(0, 1fr); gap: 16px; }
.nasbox { display: flex; flex-direction: column; min-width: 0; }
.enclosure { display: flex; flex-wrap: wrap; gap: 12px; flex: 1; padding: 14px; border: 2px solid rgba(var(--v-theme-on-surface), 0.35); border-radius: 16px; background: rgba(var(--v-theme-on-surface), 0.06); }
.pool { flex: 1 1 150px; min-width: 0; display: flex; flex-direction: column; align-items: center; justify-content: flex-end; gap: 6px; padding: 12px 8px 6px; border: 1.5px solid rgba(var(--v-theme-on-surface), 0.14); border-radius: 10px; background: rgb(var(--v-theme-surface)); }
.pool.warn { border-color: rgb(var(--v-theme-warning)); } .pool.bad { border-color: rgb(var(--v-theme-error)); }
.trays { display: flex; flex-wrap: wrap; justify-content: center; gap: 6px; }
.pname { display: flex; flex-direction: column; align-items: center; text-align: center; gap: 1px; padding: 2px 8px; border: 1px solid transparent; border-radius: 8px; }
.more { font-size: 12.5px; text-align: center; padding: 4px 8px; border: 1px solid rgba(var(--v-theme-on-surface), 0.22); border-radius: 8px; }
.health { display: inline-flex; align-items: center; gap: 4px; font-size: 12.5px; }
.health.is-ok .v-icon { color: rgb(var(--v-theme-success)); } .health.is-bad { color: rgb(var(--v-theme-error)); font-weight: 600; } .health.is-warn .v-icon { color: rgb(var(--v-theme-warning)); }
.feet { display: flex; justify-content: space-between; padding: 0 26px; }
.feet i { width: 34px; height: 6px; border-radius: 0 0 5px 5px; background: rgba(var(--v-theme-on-surface), 0.35); }

.appsbox { min-width: 0; }
.apps { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 8px; }
.app { display: flex; align-items: center; justify-content: space-between; gap: 6px; min-height: 36px; padding: 6px 12px; border: 1px solid rgba(var(--v-theme-on-surface), 0.2); border-radius: 8px; font-size: 13.5px; }
.nm { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.dot { flex: 0 0 auto; width: 18px; height: 18px; border-radius: 50%; display: inline-flex; align-items: center; justify-content: center; font-size: 11px; font-weight: 700; color: #fff; }
.bd-note { background: rgb(var(--v-theme-info)); } .bd-warn { background: rgb(var(--v-theme-warning)); color: #000; }

/* five columns: place, arrow, place, arrow, place. Rows line up because it is one grid. */
.flows { display: grid; grid-template-columns: minmax(0, 1fr) 84px minmax(0, 1fr) 84px minmax(0, 1fr); row-gap: 12px; align-items: stretch; }
.lane { display: contents; }
.col-h { font-size: 13px; font-weight: 600; opacity: 0.8; padding: 0 2px; display: flex; align-items: center; gap: 6px; }
.stack { display: flex; flex-direction: column; gap: 6px; min-width: 0; }
.node { flex: 1; display: flex; align-items: stretch; width: 100%; border: 1.5px solid rgba(var(--v-theme-on-surface), 0.22); border-radius: 10px; background: rgb(var(--v-theme-surface)); }
.node:hover { border-color: rgb(var(--v-theme-primary)); }
.node.cloud { background: rgba(var(--v-theme-info), 0.09); }
.node.off { border-style: dashed; opacity: 0.65; }
.node.b-warn { border-color: rgb(var(--v-theme-warning)); background: rgba(var(--v-theme-warning), 0.1); }
.node.b-bad { border-color: rgb(var(--v-theme-error)); background: rgba(var(--v-theme-error), 0.1); }
.main { flex: 1; min-width: 0; display: flex; gap: 10px; align-items: flex-start; padding: 12px 4px 12px 12px; border: 0; border-radius: 10px; }
.main:focus-visible, .info:focus-visible, .line:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
.side { display: flex; flex-direction: column; align-items: center; justify-content: space-between; padding: 8px 4px 4px 0; gap: 4px; }
.info { display: inline-flex; align-items: center; justify-content: center; width: 32px; height: 32px; border: 0; border-radius: 50%; opacity: 0.7; }
.side .info { margin-top: auto; }
.phone .side .info { margin-top: 0; }
.info:hover { opacity: 1; background: rgba(var(--v-theme-on-surface), 0.08); }
.ic { opacity: 0.85; flex: 0 0 auto; }
.body { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 1px; line-height: 1.35; }
.body strong { font-size: 14.5px; } .state { font-size: 13.5px; }
.extra { display: flex; align-items: center; gap: 6px; padding: 6px 10px; min-height: 32px; font-size: 12.5px; border: 1px solid rgba(var(--v-theme-on-surface), 0.22); border-radius: 8px; }
.extra.off { border-style: dashed; }
.extra.x-warn { border-color: rgb(var(--v-theme-warning)); background: rgba(var(--v-theme-warning), 0.1); }
.extra.x-bad { border-color: rgb(var(--v-theme-error)); background: rgba(var(--v-theme-error), 0.1); }
.proof { display: inline-flex; align-items: center; gap: 4px; font-size: 12.5px; opacity: 0.85; }
.proof.p-seal .v-icon { color: rgb(var(--v-theme-success)); } .proof.p-fail { color: rgb(var(--v-theme-error)); opacity: 1; }
.vitals { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 8px; }
.vital { display: inline-flex; align-items: center; gap: 6px; min-height: 32px; padding: 4px 10px; font-size: 12.5px; border: 1px solid rgba(var(--v-theme-on-surface), 0.22); border-radius: 8px; }
.vital.off { border-style: dashed; opacity: 0.7; }
.vital.v-warn { border-color: rgb(var(--v-theme-warning)); } .vital.v-bad { border-color: rgb(var(--v-theme-error)); color: rgb(var(--v-theme-error)); }

.line { position: relative; align-self: stretch; min-height: 40px; border: 0; padding: 0; width: 100%; color: rgba(var(--v-theme-on-surface), 0.45); }
.line.span { grid-column: span 3; }
.line::before { content: ''; position: absolute; left: 4px; right: 10px; top: 50%; border-top: 2.5px solid currentColor; }
.line::after { content: ''; position: absolute; right: 3px; top: 50%; margin-top: -4.75px; border: 6px solid transparent; border-left: 8px solid currentColor; border-right: 0; }
.line span { position: absolute; left: 0; right: 4px; bottom: calc(50% + 6px); text-align: center; font-size: 12px; line-height: 1.25; color: rgb(var(--v-theme-on-surface)); opacity: 0.85; }
.line.ok { color: rgb(var(--v-theme-success)); } .line.note { color: rgb(var(--v-theme-info)); }
.line.warn { color: rgb(var(--v-theme-warning)); } .line.bad { color: rgb(var(--v-theme-error)); }
.line.bad::before, .line.wait::before, .line.off::before { border-top-style: dashed; }
.line.run { color: rgb(var(--v-theme-primary)); }
.line.run::before { border: 0; height: 3px; margin-top: -1.5px; background: repeating-linear-gradient(90deg, currentColor 0 8px, transparent 8px 14px); animation: flow 1s linear infinite; }
@keyframes flow { to { background-position-x: 28px; } }

/* a phone: the same three places, read downwards */
.phone { gap: 14px; max-width: 460px; margin: 0 auto; }
.phone .top { grid-template-columns: minmax(0, 1fr); gap: 14px; }
.phone .enclosure { gap: 8px; padding: 10px; }
.phone .pool { flex-basis: 130px; padding: 10px 6px 4px; }
.phone .apps { grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 6px; }
.phone .app { min-height: 32px; padding: 4px 8px; font-size: 12.5px; }
.phone .dot { width: 14px; height: 14px; font-size: 9.5px; }
.phone .main { padding: 8px 4px 8px 10px; }
.phone .side { flex-direction: row; align-items: center; padding: 0 4px 0 0; }
.phone .hd { margin-bottom: 8px; }
.phone .flows { display: flex; flex-direction: column; gap: 14px; }
.phone .lane { display: flex; flex-direction: column; }
.lane-h { margin: 0 0 6px; }
.phone .line { min-height: 26px; }
.phone .line::before { left: 23px; right: auto; top: 2px; bottom: 8px; border-top: 0; border-left: 2.5px solid currentColor; }
.phone .line::after { left: 18.5px; right: auto; top: auto; bottom: 1px; margin: 0; border: 6px solid transparent; border-top: 8px solid currentColor; border-bottom: 0; }
.phone .line span { left: 40px; right: 0; bottom: auto; top: 50%; transform: translateY(-50%); text-align: left; }
.phone .line.bad::before, .phone .line.wait::before, .phone .line.off::before { border-left-style: dashed; }
.phone .line.run::before { border: 0; width: 3px; height: auto; left: 23px; margin: 0; background: repeating-linear-gradient(180deg, currentColor 0 8px, transparent 8px 14px); animation: flowv 1s linear infinite; }
@keyframes flowv { to { background-position-y: 28px; } }
@media (prefers-reduced-motion: reduce) { .line.run::before { animation: none !important; } }
</style>
