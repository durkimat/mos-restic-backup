<template>
  <div data-test="strip-wrap">
    <div class="d-flex align-baseline flex-wrap mb-2" style="gap: 4px 12px">
      <h3 class="text-subtitle-1">At a glance</h3>
      <span class="text-caption text-medium-emphasis" data-test="strip-summary">{{ summary }}</span>
    </div>
    <div class="strip" data-test="strip">
      <button v-for="t in tiles" :key="t.id" type="button" class="tile" :class="[{ off: !t.use }, t.use && t.badge && 'b-' + t.badge]" :data-test="'tile-' + t.id" :aria-label="aria(t)" :title="aria(t)" @click="open = t">
        <span class="sym"><v-icon size="28">{{ t.icon }}</v-icon><v-icon v-if="t.use && t.tested !== 'none'" class="mark" size="14" :color="t.tested === 'fail' ? 'warning' : t.tested === 'seal' ? 'success' : undefined">{{ MARK[t.tested] }}</v-icon></span>
        <span v-if="t.use && t.badge" class="badge" :class="'bd-' + t.badge"><v-icon size="16" :class="{ spin: t.badge === 'run' }">{{ BADGE[t.badge].icon }}</v-icon></span>
        <span v-if="t.use && t.count" class="pill" data-test="tile-count">{{ t.count }}</span>
        <span class="lbl">{{ t.label }}</span>
        <span v-if="!t.use" class="sub">{{ t.offText || (t.id === 'boot' ? 'Not scheduled' : 'Not in use') }}</span>
      </button>
    </div>
    <div class="mt-2"><v-btn size="x-small" variant="text" prepend-icon="mdi-help-circle-outline" data-test="legend-btn" @click="legend = !legend">What do the symbols mean?</v-btn></div>
    <div v-if="legend" class="legend" data-test="legend">
      <div v-for="(b, k) in BADGE" :key="k" class="d-flex align-center" style="gap: 8px"><span class="badge static" :class="'bd-' + k"><v-icon size="16">{{ b.icon }}</v-icon></span>{{ b.text }}</div>
      <div class="d-flex align-center" style="gap: 8px"><v-icon size="16" color="success">mdi-check-decagram</v-icon>A test passed recently</div>
      <div class="d-flex align-center" style="gap: 8px"><v-icon size="16">mdi-decagram-outline</v-icon>Not tested yet, or only some of it</div>
      <div class="d-flex align-center" style="gap: 8px"><v-icon size="16" color="warning">mdi-alert</v-icon>A test failed</div>
      <div class="d-flex align-center" style="gap: 8px"><span class="tile-off-sample" />Greyed out with a dashed edge: not in use, so it has no status</div>
    </div>

    <TileSheet :tile="open" @close="open = null" @go="go" @hide="hide" />
  </div>
</template>

<script setup>
import { ref } from 'vue';
import TileSheet from './TileSheet.vue';
import { BADGE, MARK } from '../lib/badges.js';

defineProps({ tiles: { type: Array, default: () => [] }, summary: { type: String, default: '' } });
const emit = defineEmits(['go', 'hide']);
const open = ref(null); const legend = ref(false);
const aria = (t) => `${t.label}: ${t.use ? (BADGE[t.badge] ? BADGE[t.badge].text : 'in use') : t.id === 'boot' ? 'not scheduled' : 'not in use'}`;
function hide(id) { open.value = null; emit('hide', id); }
function go(l) { open.value = null; emit('go', l); }
</script>

<style scoped>
.strip { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; }
@media (min-width: 700px) { .strip { grid-template-columns: repeat(auto-fill, minmax(96px, 1fr)); } }
.tile { position: relative; display: flex; flex-direction: column; align-items: center; justify-content: flex-start; gap: 4px; min-height: 84px; padding: 10px 4px 6px; border: 1px solid rgba(var(--v-border-color), 0.35); border-radius: 12px; background: rgb(var(--v-theme-surface)); color: inherit; cursor: pointer; font: inherit; }
.tile:hover, .tile:focus-visible { border-color: rgb(var(--v-theme-primary)); outline: none; }
.tile.b-warn { background: rgba(var(--v-theme-warning), 0.1); border-color: rgb(var(--v-theme-warning)); }
.tile.b-bad { background: rgba(var(--v-theme-error), 0.1); border: 2px solid rgb(var(--v-theme-error)); }
.tile.off .sub { opacity: 1; }
.tile.off { opacity: 0.75; border-style: dashed; background: transparent; }
.sym { position: relative; display: inline-flex; width: 44px; height: 44px; align-items: center; justify-content: center; border-radius: 50%; background: rgba(var(--v-theme-primary), 0.1); }
.tile.off .sym { background: rgba(var(--v-border-color), 0.2); }
.mark { position: absolute; right: -4px; bottom: -4px; background: rgb(var(--v-theme-surface)); border-radius: 50%; }
.badge { position: absolute; top: 6px; right: 8px; width: 20px; height: 20px; border-radius: 50%; display: inline-flex; align-items: center; justify-content: center; color: #fff; background: rgb(var(--v-theme-on-surface-variant, 100, 100, 100)); }
.badge.static { position: static; flex: none; }
.bd-ok { background: rgb(var(--v-theme-success)); }
.bd-run { background: rgb(var(--v-theme-primary)); }
.bd-note { background: rgb(var(--v-theme-info)); border-radius: 6px; }
.bd-warn { background: rgb(var(--v-theme-warning)); border-radius: 4px; }
.bd-bad { background: rgb(var(--v-theme-error)); border-radius: 4px; }
.bd-wait, .bd-you { background: transparent; color: rgb(var(--v-theme-on-surface)); border: 1.5px solid rgba(var(--v-border-color), 0.6); }
.pill { position: absolute; top: 4px; left: 8px; min-width: 18px; padding: 0 5px; height: 18px; border-radius: 9px; font-size: 11px; line-height: 18px; text-align: center; color: #fff; background: #1565c0; }
.lbl { font-size: 12px; line-height: 1.2; text-align: center; }
.sub { font-size: 10px; opacity: 0.8; }
.legend { display: grid; gap: 6px; font-size: 13px; padding: 10px; border-radius: 8px; background: rgba(var(--v-theme-on-surface), 0.05); margin-top: 6px; }
.tile-off-sample { width: 16px; height: 16px; border: 1.5px dashed rgba(var(--v-border-color), 0.8); border-radius: 4px; opacity: 0.6; flex: none; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
</style>
