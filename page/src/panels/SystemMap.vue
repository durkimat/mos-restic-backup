<template>
  <div data-test="system-map">
    <!-- a computer: the picture -->
    <svg v-if="!compact" class="map" viewBox="0 0 1000 540" role="group" aria-label="A map of your NAS, its boot flashes, disks, apps and the off-site cloud" data-test="map-svg">
      <defs><marker id="arr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor" /></marker></defs>

      <!-- apps -->
      <g class="zone"><rect x="14" y="40" width="226" height="470" rx="14" /><text x="30" y="68" class="zt">Apps ({{ apps.length }})</text></g>
      <g v-for="(a, i) in shownApps" :key="a.name" class="item" role="button" tabindex="0" :aria-label="a.name + (a.update.available ? ', update available' : '')" :data-test="'map-app-' + a.name" @click="$emit('app', a.name)" @keydown.enter="$emit('app', a.name)">
        <rect :x="28" :y="82 + i * 36" width="198" height="30" rx="8" /><text :x="42" :y="102 + i * 36" class="t">{{ a.name }}</text>
        <template v-if="a.update.available"><circle :cx="208" :cy="97 + i * 36" r="7" class="bd-note" /><text :x="208" :y="101 + i * 36" class="g">↑</text></template>
        <template v-else-if="a.attention"><circle :cx="208" :cy="97 + i * 36" r="7" class="bd-warn" /><text :x="208" :y="101 + i * 36" class="g">!</text></template>
      </g>
      <g v-if="apps.length > shownApps.length" class="item" role="button" tabindex="0" data-test="map-apps-more" @click="$emit('go', { tab: 'apps' })" @keydown.enter="$emit('go', { tab: 'apps' })"><rect x="28" :y="82 + shownApps.length * 36" width="198" height="30" rx="8" /><text x="42" :y="102 + shownApps.length * 36" class="t sub">+ {{ apps.length - shownApps.length }} more</text></g>

      <!-- the NAS -->
      <g class="zone"><rect x="270" y="14" width="440" height="512" rx="16" /><text x="290" y="40" class="zt">Your NAS</text></g>
      <rect x="290" y="56" width="380" height="132" rx="12" class="chassis" /><g v-for="i in 4" :key="i"><rect :x="304 + (i - 1) * 90" y="70" width="78" height="82" rx="6" class="bay" /></g>
      <circle v-for="i in 4" :key="'l' + i" :cx="343 + (i - 1) * 90" cy="166" r="3.5" class="led" />
      <!-- the boot flashes plugged into the side of the chassis -->
      <g class="item stick" role="button" tabindex="0" aria-label="Main boot flash" data-test="map-flash-main" @click="open('spare')" @keydown.enter="open('spare')"><rect x="662" y="78" width="58" height="18" rx="4" /><text x="691" y="91" class="t s c">MOS</text></g>
      <g v-if="spare.use" class="item stick" role="button" tabindex="0" aria-label="Spare boot flash" data-test="map-flash-spare" @click="open('spare')" @keydown.enter="open('spare')"><rect x="662" y="124" width="58" height="18" rx="4" /><text x="691" y="137" class="t s c">SPARE</text><circle cx="722" cy="124" r="8" :class="'bd-' + (spare.badge || 'ok')" /><text x="722" y="128" class="g">{{ GLYPH[spare.badge || 'ok'] }}</text></g>
      <g v-else class="item stick off" data-test="map-flash-spare-off"><rect x="662" y="124" width="58" height="18" rx="4" /><text x="691" y="137" class="t s c">none</text></g>
      <g v-if="boot.use" class="item" role="button" tabindex="0" aria-label="Weekly boot test" data-test="map-boot" @click="open('boot')" @keydown.enter="open('boot')"><rect x="540" y="192" width="124" height="18" rx="6" /><text x="550" y="205" class="t s">Boot test</text><circle cx="650" cy="201" r="7" :class="'bd-' + (boot.badge || 'wait')" /><text x="650" y="205" class="g">{{ GLYPH[boot.badge || 'wait'] }}</text></g>
      <g v-else class="item off" data-test="map-boot-off"><rect x="500" y="192" width="164" height="18" rx="6" /><text x="510" y="205" class="t s">Boot test: not in use</text></g>

      <!-- the pools: mirrored pairs -->
      <g v-for="(p, i) in pools" :key="p.mount" class="item pool" role="button" tabindex="0" :aria-label="p.name + ', ' + p.state" :data-test="'map-pool-' + p.name" @click="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.enter="$emit('go', { tab: 'home', path: 'home/disks' })">
        <rect :x="290 + i * 196" y="214" width="184" height="150" rx="12" :class="p.bad ? 'pbad' : ''" />
        <text :x="304 + i * 196" y="238" class="t b">{{ p.name }}</text><text :x="304 + i * 196" y="256" class="t s sub">{{ p.profile }} · {{ p.present }}/{{ p.devices }} disks</text>
        <g v-for="d in p.devices" :key="d"><rect :x="304 + i * 196 + (d - 1) * 80" y="272" width="66" height="30" rx="5" :class="'disk' + (d > p.present ? ' gone' : '')" /><text :x="337 + i * 196 + (d - 1) * 80" y="291" class="t s c">{{ d > p.present ? 'missing' : 'disk' }}</text></g>
        <path v-if="p.devices > 1" :d="`M${337 + i * 196} 308 v10 h80 v-10`" class="mirror" /><text :x="377 + i * 196" y="334" class="t s c sub">mirror</text>
        <circle :cx="168 + 290 + i * 196" cy="228" r="9" :class="'bd-' + (p.bad ? 'bad' : 'ok')" /><text :x="168 + 290 + i * 196" y="232" class="g">{{ p.bad ? '!' : '✓' }}</text>
      </g>
      <!-- the backup of the pools, on the second pool pair -->
      <g v-if="local.use" class="item" role="button" tabindex="0" aria-label="Local backup" data-test="map-local" @click="open('local')" @keydown.enter="open('local')"><rect x="340" y="420" width="260" height="56" rx="10" /><text x="356" y="444" class="t b">Local backup</text><text x="356" y="462" class="t s sub">{{ short(local) }}</text><circle cx="584" cy="436" r="9" :class="'bd-' + local.badge" /><text x="584" y="440" class="g">{{ GLYPH[local.badge] }}</text></g>

      <!-- the cloud -->
      <g class="cloudg" aria-hidden="true"><circle cx="835" cy="140" r="66" /><circle cx="900" cy="108" r="68" /><circle cx="942" cy="160" r="48" /><rect x="784" y="118" width="206" height="116" rx="52" /></g>
      <text x="800" y="78" class="zt">OneDrive (off-site)</text>
      <g v-if="flashcopy.use" class="item" role="button" tabindex="0" aria-label="Off-site copy of the boot flash" data-test="map-flashcopy" @click="open('flashcopy')" @keydown.enter="open('flashcopy')"><rect x="790" y="92" width="180" height="46" rx="8" /><text x="802" y="112" class="t s">Boot flash copy</text><text x="802" y="128" class="t s sub">{{ short(flashcopy, 26) }}</text><circle cx="954" cy="104" r="8" :class="'bd-' + flashcopy.badge" /><text x="954" y="108" class="g">{{ GLYPH[flashcopy.badge] }}</text></g>
      <g v-if="offsite.use" class="item" role="button" tabindex="0" aria-label="Off-site backups" data-test="map-offsite" @click="open('offsite')" @keydown.enter="open('offsite')"><rect x="790" y="152" width="180" height="46" rx="8" /><text x="802" y="172" class="t s">Backups</text><text x="802" y="188" class="t s sub">{{ short(offsite, 26) }}</text><circle cx="954" cy="164" r="8" :class="'bd-' + offsite.badge" /><text x="954" y="168" class="g">{{ GLYPH[offsite.badge] }}</text></g>

      <!-- the lines: what is copied where -->
      <path :d="`M${apps.length ? 240 : 240} 300 H290`" class="line data" marker-end="url(#arr)" data-test="line-data" />
      <path v-if="local.use && pools.length > 1" d="M382 364 V382 H578 V364" :class="'line ' + cls(local)" /><path v-if="local.use" :d="pools.length > 1 ? 'M480 382 V420' : 'M382 364 V420'" :class="'line ' + cls(local)" marker-end="url(#arr)" data-test="line-local" />
      <path v-if="local.use && offsite.use" :class="'line ' + cls(offsite)" d="M600 448 H740 V176 H788" marker-end="url(#arr)" data-test="line-offsite" />
      <path v-if="flashcopy.use" :class="'line ' + cls(flashcopy)" d="M720 87 H752 V115 H788" marker-end="url(#arr)" data-test="line-flash" />
      <path v-if="spare.use" class="line sync" d="M691 96 V124" marker-end="url(#arr)" />
    </svg>

    <!-- a phone: the same picture, drawn tall -->
    <svg v-else class="map phone" :viewBox="`0 0 360 ${668 + shift}`" role="group" aria-label="A map of your NAS, its boot flashes, disks, apps and the off-site cloud" data-test="map-svg-phone">
      <defs><marker id="arr2" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor" /></marker></defs>
      <!-- apps: three columns of named pills -->
      <g class="item" role="button" tabindex="0" :aria-label="'Apps, ' + apps.length" data-test="stack-apps" @click="$emit('go', { tab: 'apps' })" @keydown.enter="$emit('go', { tab: 'apps' })"><rect x="8" y="8" width="344" :height="42 + Math.ceil(Math.min(apps.length, 12) / 3) * 32 + 4" rx="12" /><text x="22" y="30" class="t b">Apps ({{ apps.length }})</text><text x="338" y="30" class="t s sub" text-anchor="end">{{ upCount ? upCount + ' update' + (upCount === 1 ? '' : 's') + ' ready' : 'all up to date' }}</text></g>
      <g v-for="(a, i) in apps.slice(0, 12)" :key="a.name" class="item" role="button" tabindex="0" :aria-label="a.name" :data-test="'map-app-' + a.name" @click.stop="$emit('app', a.name)" @keydown.enter.stop="$emit('app', a.name)">
        <rect :x="18 + (i % 3) * 110" :y="40 + Math.floor(i / 3) * 32" width="104" height="26" rx="13" class="pill" />
        <text :x="30 + (i % 3) * 110" :y="57 + Math.floor(i / 3) * 32" class="t s">{{ a.name.length > 11 ? a.name.slice(0, 10) + '…' : a.name }}</text>
        <circle v-if="a.update.available" :cx="94 + (i % 3) * 110" :cy="53 + Math.floor(i / 3) * 32" r="6" class="bd-note" /><circle v-else-if="a.attention" :cx="94 + (i % 3) * 110" :cy="53 + Math.floor(i / 3) * 32" r="6" class="bd-warn" />
      </g>

      <g :transform="`translate(0 ${shift})`">
        <path d="M180 56 V86" class="line data" marker-end="url(#arr2)" data-test="line-data" />
        <!-- the NAS: front view, the flashes plugged in below it, the pools, and the local backup -->
        <g class="zone"><rect x="8" y="90" width="344" height="382" rx="14" /></g><text x="22" y="112" class="zt">Your NAS</text>
        <rect x="22" y="122" width="316" height="86" rx="10" class="chassis" /><g v-for="i in 4" :key="i"><rect :x="32 + (i - 1) * 76" y="132" width="66" height="50" rx="5" class="bay" /><circle :cx="65 + (i - 1) * 76" cy="196" r="3" class="led" /></g>
        <g class="item stick" role="button" tabindex="0" aria-label="Main boot flash" data-test="map-flash-main" @click="open('spare')" @keydown.enter="open('spare')"><rect x="40" y="210" width="64" height="22" rx="5" /><text x="72" y="225" class="t s c">MOS</text></g>
        <g v-if="spare.use" class="item stick" role="button" tabindex="0" aria-label="Spare boot flash" data-test="map-flash-spare" @click="open('spare')" @keydown.enter="open('spare')"><rect x="128" y="210" width="64" height="22" rx="5" /><text x="160" y="225" class="t s c">SPARE</text><circle cx="192" cy="212" r="8" :class="'bd-' + (spare.badge || 'ok')" /><text x="192" y="216" class="g">{{ GLYPH[spare.badge || 'ok'] }}</text></g>
        <g v-else class="item stick off" data-test="map-flash-spare-off"><rect x="128" y="210" width="64" height="22" rx="5" /><text x="160" y="225" class="t s c">none</text></g>
        <path v-if="spare.use" d="M104 221 H126" class="line sync" marker-end="url(#arr2)" />
        <g v-if="boot.use" class="item" role="button" tabindex="0" aria-label="Weekly boot test" data-test="map-boot" @click="open('boot')" @keydown.enter="open('boot')"><rect x="216" y="210" width="118" height="22" rx="6" /><text x="226" y="225" class="t s">Boot test</text><circle cx="320" cy="221" r="7" :class="'bd-' + (boot.badge || 'wait')" /><text x="320" y="225" class="g">{{ GLYPH[boot.badge || 'wait'] }}</text></g>
        <g v-else class="item off" data-test="map-boot-off"><rect x="216" y="210" width="118" height="22" rx="6" /><text x="226" y="225" class="t s">Boot test: off</text></g>
        <g v-for="(p, i) in pools" :key="p.mount" class="item pool" role="button" tabindex="0" :aria-label="p.name + ', ' + p.state" :data-test="'map-pool-' + p.name" @click="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.enter="$emit('go', { tab: 'home', path: 'home/disks' })">
          <rect :x="22 + i * 164" y="248" width="152" height="122" rx="10" :class="p.bad ? 'pbad' : ''" />
          <text :x="32 + i * 164" y="268" class="t b">{{ p.name.replace('_raid1', '') }}</text><text :x="32 + i * 164" y="284" class="t s sub">{{ p.profile }} · {{ p.present }}/{{ p.devices }} disks</text>
          <g v-for="d in p.devices" :key="d"><rect :x="34 + i * 164 + (d - 1) * 64" y="296" width="54" height="26" rx="5" :class="'disk' + (d > p.present ? ' gone' : '')" /><text :x="61 + i * 164 + (d - 1) * 64" y="313" class="t s c">{{ d > p.present ? 'missing' : 'disk' }}</text></g>
          <path v-if="p.devices > 1" :d="`M${61 + i * 164} 326 v8 h64 v-8`" class="mirror" /><text :x="93 + i * 164" y="354" class="t s c sub">mirror</text>
          <circle :cx="150 + i * 164" cy="260" r="8" :class="'bd-' + (p.bad ? 'bad' : 'ok')" /><text :x="150 + i * 164" y="264" class="g">{{ p.bad ? '!' : '✓' }}</text>
        </g>
        <path v-if="local.use && pools.length > 1" d="M98 370 V382 H262 V370" :class="'line ' + cls(local)" /><path v-if="local.use" :d="pools.length > 1 ? 'M180 382 V392' : 'M180 370 V392'" :class="'line ' + cls(local)" marker-end="url(#arr2)" data-test="line-local" />
        <g v-if="local.use" class="item" role="button" tabindex="0" aria-label="Local backup" data-test="map-local" @click="open('local')" @keydown.enter="open('local')"><rect x="60" y="396" width="240" height="46" rx="10" /><text x="76" y="416" class="t b">Local backup</text><text x="76" y="432" class="t s sub">{{ short(local, 26) }}</text><circle cx="282" cy="419" r="9" :class="'bd-' + local.badge" /><text x="282" y="423" class="g">{{ GLYPH[local.badge] }}</text></g>

        <!-- the cloud, right under the NAS -->
        <g class="cloudg" aria-hidden="true"><circle cx="100" cy="556" r="52" /><circle cx="180" cy="538" r="62" /><circle cx="262" cy="556" r="52" /><rect x="48" y="548" width="264" height="104" rx="46" /></g>
        <text x="180" y="506" class="zt" text-anchor="middle">OneDrive (off-site)</text>
        <g v-if="flashcopy.use" class="item" role="button" tabindex="0" aria-label="Off-site copy of the boot flash" data-test="map-flashcopy" @click="open('flashcopy')" @keydown.enter="open('flashcopy')"><rect x="60" y="518" width="240" height="44" rx="8" /><text x="74" y="538" class="t s">Boot flash copy</text><text x="74" y="554" class="t s sub">{{ short(flashcopy, 26) }}</text><circle cx="284" cy="530" r="8" :class="'bd-' + flashcopy.badge" /><text x="284" y="534" class="g">{{ GLYPH[flashcopy.badge] }}</text></g>
        <g v-if="offsite.use" class="item" role="button" tabindex="0" aria-label="Off-site backups" data-test="map-offsite" @click="open('offsite')" @keydown.enter="open('offsite')"><rect x="60" y="574" width="240" height="44" rx="8" /><text x="74" y="594" class="t s">Backups</text><text x="74" y="610" class="t s sub">{{ short(offsite, 26) }}</text><circle cx="284" cy="586" r="8" :class="'bd-' + offsite.badge" /><text x="284" y="590" class="g">{{ GLYPH[offsite.badge] }}</text></g>
        <path v-if="local.use && offsite.use" :class="'line ' + cls(offsite)" d="M300 419 H338 V596 H304" marker-end="url(#arr2)" data-test="line-offsite" />
        <path v-if="flashcopy.use" :class="'line ' + cls(flashcopy)" d="M72 232 V240 H14 V540 H58" marker-end="url(#arr2)" data-test="line-flash" />
      </g>
    </svg>

    <TileSheet :tile="sheet" @close="sheet = null" @go="go" @hide="$emit('hide', $event)" />
    <v-btn size="x-small" variant="text" class="mt-2" prepend-icon="mdi-format-list-bulleted" data-test="map-list-btn" @click="list = !list">{{ list ? 'Hide the list' : 'Show the map as a list' }}</v-btn>
    <ul v-if="list" class="pl-5 text-body-2" data-test="map-list"><li v-for="t in tiles" :key="t.id">{{ t.label }}: {{ t.use ? BADGE[t.badge].text : 'not in use' }}</li><li v-for="p in pools" :key="p.mount">{{ p.name }}: {{ p.bad ? 'problem' : `${p.present} of ${p.devices} disks, ${p.profile}` }}</li></ul>
  </div>
</template>

<script setup>
import { ref, computed } from 'vue';
import TileSheet from './TileSheet.vue';
import { BADGE } from '../lib/badges.js';

const props = defineProps({ tiles: Array, status: Object, apps: { type: Array, default: () => [] }, compact: Boolean });
const emit = defineEmits(['go', 'app', 'hide']);
const sheet = ref(null); const list = ref(false);
const GLYPH = { ok: '✓', run: '⟳', wait: '…', you: '☺', note: 'i', warn: '!', bad: '!' };
const tile = (id) => (props.tiles || []).find((t) => t.id === id) || { use: false, badge: null, lines: [], tested: 'none' };
const spare = computed(() => tile('spare')); const boot = computed(() => tile('boot')); const local = computed(() => tile('local'));
const offsite = computed(() => tile('offsite')); const flashcopy = computed(() => tile('flashcopy'));
const nasTiles = computed(() => ['spare', 'boot', 'local'].map((id) => (props.tiles || []).find((x) => x.id === id)).filter(Boolean));
const cloudTiles = computed(() => ['offsite', 'flashcopy'].map((id) => (props.tiles || []).find((x) => x.id === id)).filter(Boolean));
const shift = computed(() => Math.ceil(Math.min(props.apps.length, 12) / 3) * 32 + 8);
const shownApps = computed(() => props.apps.slice(0, 11));
const upCount = computed(() => props.apps.filter((a) => a.update.available).length);
const pools = computed(() => {
  const dp = (props.status && props.status.readiness && props.status.readiness.disks && props.status.readiness.disks.pools) || [];
  const sp = (props.status && props.status.snapshots && props.status.snapshots.summary && props.status.snapshots.summary.pools) || [];
  return dp.slice(0, 2).map((p) => { const x = sp.find((q) => q.mount === p.mount) || {}; return { mount: p.mount, name: p.mount.split('/').pop(), devices: Math.min(p.devices, 4), present: p.present, profile: p.data_profile || '', bad: p.missing > 0 || p.present < p.devices || (x.device_errors || 0) > 0 || /^(single|raid0)$/i.test(p.data_profile || ''), state: p.missing ? 'missing a disk' : 'ok' }; });
});
const short = (t, n = 30) => { const x = (t.sum || t.lines[0] || '').replace(/\s+/g, ' '); return x.length > n ? `${x.slice(0, n - 1)}…` : x; };
// a line carries the state of the copy it shows: solid = last copy fine, moving dashes = copying now, broken = failed
const cls = (t) => ({ ok: 'ok', run: 'run', wait: 'wait', note: 'note', warn: 'warn', bad: 'bad' }[t.badge] || 'wait');
function open(id) { sheet.value = tile(id); sheet.value = { ...sheet.value, id }; }
function go(l) { sheet.value = null; emit('go', l); }
</script>

<style scoped>
.map { width: 100%; height: auto; display: block; color: rgb(var(--v-theme-on-surface)); font-family: inherit; }
.zone rect { fill: rgba(var(--v-theme-primary), 0.04); stroke: rgba(var(--v-border-color), 0.4); }
.zt { font-size: 15px; font-weight: 600; fill: currentColor; }
.chassis { fill: rgba(var(--v-theme-on-surface), 0.08); stroke: rgba(var(--v-border-color), 0.6); stroke-width: 1.5; }
.bay { fill: rgba(var(--v-theme-on-surface), 0.1); stroke: rgba(var(--v-border-color), 0.4); }
.led { fill: rgb(var(--v-theme-success)); }
.item rect, .pool rect { fill: rgb(var(--v-theme-surface)); stroke: rgba(var(--v-border-color), 0.6); cursor: pointer; }
.item { cursor: pointer; outline: none; }
.item:hover rect, .item:focus-visible rect { stroke: rgb(var(--v-theme-primary)); stroke-width: 2; }
.item.off rect { stroke-dasharray: 4 3; fill: transparent; opacity: 0.6; }
.item.off text { opacity: 0.6; }
.stick rect { fill: rgba(var(--v-theme-primary), 0.2); }
.pool rect.pbad { stroke: rgb(var(--v-theme-error)); stroke-width: 2.5; }
.disk { fill: rgba(var(--v-theme-on-surface), 0.12) !important; }
.disk.gone { stroke: rgb(var(--v-theme-error)) !important; stroke-dasharray: 4 3; fill: transparent !important; }
.mirror { fill: none; stroke: rgba(var(--v-border-color), 0.9); stroke-width: 2; }
.t { font-size: 14px; fill: currentColor; } .t.s { font-size: 12px; } .t.b { font-weight: 600; } .t.c { text-anchor: middle; } .sub { opacity: 0.7; }
.g { font-size: 11px; font-weight: 700; text-anchor: middle; fill: #fff; }
.g.dark { fill: rgb(var(--v-theme-on-surface)); font-size: 12px; }
.dot { fill: rgba(var(--v-theme-primary), 0.16); stroke: rgba(var(--v-border-color), 0.5); }
.phone { max-width: 420px; margin: 0 auto; }
.pill { fill: rgb(var(--v-theme-surface)); }
.cloudg { fill: rgb(var(--v-theme-primary)); opacity: 0.09; }
.line { fill: none; stroke-width: 2.5; color: rgba(var(--v-border-color), 0.9); stroke: currentColor; }
.line.data { stroke-dasharray: 2 5; }
.line.ok { color: rgb(var(--v-theme-success)); } .line.note { color: rgb(var(--v-theme-info)); } .line.warn { color: rgb(var(--v-theme-warning)); }
.line.bad { color: rgb(var(--v-theme-error)); stroke-dasharray: 10 8; } .line.wait { stroke-dasharray: 6 6; }
.line.run { color: rgb(var(--v-theme-primary)); stroke-dasharray: 8 6; animation: flow 1s linear infinite; }
.line.sync { color: rgb(var(--v-theme-primary)); stroke-dasharray: 3 3; }
@keyframes flow { to { stroke-dashoffset: -28; } }
@media (prefers-reduced-motion: reduce) { .line.run { animation: none; } }
.bd-ok { fill: rgb(var(--v-theme-success)); background: rgb(var(--v-theme-success)); } .bd-run { fill: rgb(var(--v-theme-primary)); background: rgb(var(--v-theme-primary)); }
.bd-note { fill: rgb(var(--v-theme-info)); background: rgb(var(--v-theme-info)); } .bd-warn { fill: rgb(var(--v-theme-warning)); background: rgb(var(--v-theme-warning)); }
.bd-bad { fill: rgb(var(--v-theme-error)); background: rgb(var(--v-theme-error)); } .bd-wait, .bd-you { fill: rgba(var(--v-border-color), 0.9); background: rgba(var(--v-border-color), 0.6); }
.stack { display: flex; flex-direction: column; align-items: stretch; gap: 4px; }
.box { display: flex; align-items: center; gap: 10px; padding: 12px; border: 1px solid rgba(var(--v-border-color), 0.4); border-radius: 12px; background: rgb(var(--v-theme-surface)); color: inherit; font: inherit; text-align: left; flex-direction: row; }
.box.nas, .box.cloud-box { flex-direction: column; align-items: stretch; }
.down { align-self: center; }
.row { display: flex; align-items: center; gap: 8px; min-height: 44px; padding: 4px 6px; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); background: none; color: inherit; font: inherit; text-align: left; cursor: pointer; }
.row.off { opacity: 0.55; }
.chip { font-size: 11px; padding: 2px 8px; border-radius: 10px; color: #fff; }
.chip.bd-wait, .chip.bd-you { color: inherit; }
.sub.d-block { display: block; }
</style>
