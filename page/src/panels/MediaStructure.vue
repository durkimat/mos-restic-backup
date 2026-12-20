<template>
  <div data-test="media-structure">
    <svg class="mstruct" viewBox="0 0 360 600" role="group" aria-label="How your media library is built: apps see one combined library, made of a local folder on your disks and a cloud folder, kept in step by the mover" :data-state="mover.state">
      <defs><marker id="mar" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor" /></marker></defs>

      <g class="box"><rect x="14" y="6" width="332" height="50" rx="12" /><text x="30" y="28" class="t b">Your media apps</text><text x="30" y="45" class="t s sub">Jellyfin and others see ONE library</text></g>
      <path d="M180 56 V84" class="ln data" marker-end="url(#mar)" />

      <g class="box" :class="poolCls" data-test="struct-pool"><rect x="14" y="88" width="332" height="96" rx="12" /><text x="30" y="110" class="t b">One combined library</text>
        <text x="30" y="127" class="t s sub">{{ pool.path || '/mnt/media-virtual-pool' }} · mergerfs</text>
        <text x="30" y="146" class="t s">{{ words[0] || 'Not mounted' }}</text><text x="30" y="162" class="t s">{{ words[1] || '' }}</text>
        <circle cx="326" cy="108" r="9" :class="'bd-' + (pool.ok ? 'ok' : 'bad')" /><text x="326" y="112" class="g">{{ pool.ok ? '✓' : '!' }}</text></g>

      <path d="M96 184 V222" class="ln" marker-end="url(#mar)" /><text x="104" y="206" class="t s sub">1st</text>
      <path d="M264 184 V222" class="ln" marker-end="url(#mar)" /><text x="272" y="206" class="t s sub">2nd</text>

      <g class="box" data-test="struct-staging"><rect x="14" y="226" width="164" height="150" rx="12" /><text x="26" y="248" class="t b">Local copy</text><text x="26" y="264" class="t s sub">{{ poolName }}</text><text x="26" y="279" class="t s sub path">{{ (staging.path || '').split('/').pop() }}</text>
        <rect x="26" y="292" width="140" height="8" rx="4" class="bar" /><rect x="26" y="292" :width="usedW" height="8" rx="4" :class="'fill ' + (lowSpace ? 'low' : '')" />
        <text x="26" y="318" class="t s">{{ staging.free_percent != null ? staging.free_percent + '% free' : '' }}</text>
        <text x="26" y="336" class="t s sub">{{ freeText }}</text><text x="26" y="354" class="t s">{{ localTotal }}</text><text x="26" y="368" class="t s sub">of media kept here</text></g>

      <g class="box" data-test="struct-mount"><rect x="190" y="226" width="156" height="150" rx="12" /><text x="202" y="248" class="t b">Cloud folder</text><text x="202" y="264" class="t s sub">rclone mount</text><text x="202" y="279" class="t s sub path">{{ short(mount.path, 22) }}</text>
        <circle cx="326" cy="244" r="9" :class="'bd-' + (mount.ok ? 'ok' : 'bad')" /><text x="326" y="248" class="g">{{ mount.ok ? '✓' : '!' }}</text>
        <text x="202" y="304" class="t s">{{ mount.ok ? 'Answering' : 'Not answering' }}</text><text x="202" y="322" class="t s sub">{{ health.rc && health.rc.ok ? 'Mount control: ready' : 'Mount control: not answering' }}</text>
        <text x="202" y="354" class="t s">{{ cloudTotal }}</text><text x="202" y="368" class="t s sub">of media in the cloud</text></g>

      <!-- the mover: from the local copy to the cloud -->
      <path d="M96 376 V418 H230 V452" :class="'ln mover ' + mover.state" marker-end="url(#mar)" data-test="struct-mover" />
      <path d="M264 376 V452" class="ln read" marker-end="url(#mar)" /><text x="272" y="420" class="t s sub">reads</text>
      <g class="chip" :class="mover.state"><rect x="24" y="398" width="190" height="26" rx="13" /><text x="119" y="415" class="t s c">{{ moverLabel }}</text></g>

      <g class="cloudg" aria-hidden="true"><circle cx="100" cy="520" r="44" /><circle cx="176" cy="508" r="54" /><circle cx="256" cy="522" r="44" /><rect x="58" y="516" width="244" height="64" rx="32" /></g>
      <g class="box nobg" data-test="struct-cloud"><text x="180" y="506" class="t b c">{{ remoteName }}</text><text x="180" y="524" class="t s sub c">{{ remote }}</text>
        <circle cx="282" cy="490" r="9" :class="'bd-' + (cloud.ok ? 'ok' : 'bad')" /><text x="282" y="494" class="g">{{ cloud.ok ? '✓' : '!' }}</text>
        <text x="180" y="550" class="t s c">{{ cloud.ok ? 'Reachable' : 'Not reachable' }}</text></g>
    </svg>
  </div>
</template>

<script setup>
import { computed } from 'vue';
import { moverState, policyShort, fmtMediaBytes, MODES } from '../lib/media.js';

const props = defineProps({ status: Object });
const s = computed(() => props.status || {});
const m = computed(() => s.value.media || {});
const health = computed(() => m.value.health || {});
const pool = computed(() => health.value.pool || {}); const staging = computed(() => health.value.staging || {}); const mount = computed(() => health.value.mount || {}); const cloud = computed(() => health.value.cloud || {});
const mover = computed(() => moverState(s.value));
const words = computed(() => policyShort(pool.value.create, pool.value.search));
const short = (x, n) => { const v = x || ''; return v.length > n ? `…${v.slice(-(n - 1))}` : v; };
const poolName = computed(() => (staging.value.path || '').split('/')[2] || 'disk pool');
const usedW = computed(() => (staging.value.free_percent == null ? 0 : Math.round(140 * (100 - staging.value.free_percent) / 100)));
const lowSpace = computed(() => staging.value.free_percent != null && staging.value.free_percent < 10);
const freeText = computed(() => (staging.value.free_bytes ? `${fmtMediaBytes(staging.value.free_bytes)} free` : ''));
const sums = computed(() => Object.values((m.value.check && m.value.check.dirs) || {}).reduce((a, d) => ({ l: a.l + (d.local_bytes || 0), c: a.c + (d.cloud_bytes || 0) }), { l: 0, c: 0 }));
const localTotal = computed(() => (m.value.check ? fmtMediaBytes(sums.value.l) : 'not measured yet'));
const cloudTotal = computed(() => (m.value.check ? fmtMediaBytes(sums.value.c) : 'not measured yet'));
const remote = computed(() => health.value.cloud && health.value.cloud.remote || '');
const remoteName = computed(() => (remote.value || 'Cloud').replace(/:.*$/, '').replace(/-union$/, '') || 'Cloud');
const poolCls = computed(() => (pool.value.ok === false ? 'bad' : ''));
const moverLabel = computed(() => {
  const st = mover.value.state; const sy = m.value.sync; const r = m.value.running;
  if (st === 'running') return ({ sync: (m.value.mode === 'cloud_only' ? 'Moving to the cloud' : 'Copying to the cloud'), pull: 'Bringing files down', check: 'Comparing both sides' }[r && r.kind] || 'Working');
  if (st === 'idle') return sy && sy.finished ? `${(MODES[m.value.mode || 'keep_both'] || MODES.keep_both).short} · ${mover.value.title.replace('Idle · last run ', '')}` : 'Idle';
  return ({ failed: 'Last run failed', waiting: 'Waiting', off: 'Mover off' }[st]) || '';
});
</script>

<style scoped>
.mstruct { width: 100%; max-width: 460px; height: auto; display: block; margin: 0 auto; color: rgb(var(--v-theme-on-surface)); }
.box rect { fill: rgb(var(--v-theme-surface)); stroke: rgba(var(--v-border-color), 0.55); stroke-width: 1.5; }
.box.bad rect { stroke: rgb(var(--v-theme-error)); stroke-width: 2.5; }
.t { font-size: 14px; fill: currentColor; } .t.s { font-size: 12px; } .t.b { font-weight: 600; } .t.c { text-anchor: middle; } .sub { opacity: 0.7; }
.g { font-size: 11px; font-weight: 700; text-anchor: middle; fill: #fff; }
.bd-ok { fill: rgb(var(--v-theme-success)); } .bd-bad { fill: rgb(var(--v-theme-error)); }
.ln { fill: none; stroke: currentColor; stroke-width: 2.4; opacity: 0.75; }
.ln.data { stroke-dasharray: 2 5; } .ln.read { stroke-dasharray: 2 5; opacity: 0.5; }
.ln.mover { stroke: rgb(var(--v-theme-success)); opacity: 1; }
.ln.mover.running { stroke: rgb(var(--v-theme-primary)); stroke-dasharray: 8 6; animation: flow 1s linear infinite; }
.ln.mover.waiting, .ln.mover.off { stroke: currentColor; stroke-dasharray: 6 6; opacity: 0.6; }
.ln.mover.failed { stroke: rgb(var(--v-theme-error)); stroke-dasharray: 10 8; }
@keyframes flow { to { stroke-dashoffset: -28; } }
@media (prefers-reduced-motion: reduce) { .ln.mover.running { animation: none; } }
.chip rect { fill: rgb(var(--v-theme-surface)); stroke: rgb(var(--v-theme-success)); stroke-width: 1.5; }
.chip.running rect { stroke: rgb(var(--v-theme-primary)); } .chip.failed rect { stroke: rgb(var(--v-theme-error)); } .chip.waiting rect, .chip.off rect { stroke: rgba(var(--v-border-color), 0.7); }
.bar { fill: rgba(var(--v-theme-on-surface), 0.14); stroke: none !important; } .fill { fill: rgb(var(--v-theme-primary)); stroke: none !important; } .fill.low { fill: rgb(var(--v-theme-warning)); }
.cloudg { fill: rgb(var(--v-theme-on-surface)); opacity: 0.16; }
.box.nobg rect { fill: none; }
</style>
