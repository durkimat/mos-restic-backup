<template>
  <component :is="disk ? 'button' : 'span'" :type="disk ? 'button' : undefined" class="bay" :class="[size, level]" :title="title" :aria-label="title" :data-test="disk ? 'disk-' + disk.dev.split('/').pop() : 'disk-missing'">
    <svg viewBox="0 0 40 106" aria-hidden="true">
      <rect x="2" y="2" width="36" height="102" rx="5" :class="['tray', level, { gone: !disk, pbad: !disk }]" />
      <template v-if="disk">
        <template v-if="size === 'full'"><path v-for="v in 5" :key="v" :d="`M11 ${30 + v * 8}h18`" class="vent" /><rect x="9" y="80" width="22" height="16" rx="4" class="latch" /></template>
        <circle cx="20" cy="18" r="10" :class="['lamp', level]" />
        <path v-if="level === 'ok'" d="M15 18l4 4 7-8" class="sym" /><path v-else-if="level === 'warn'" d="M20 12v7M20 23.5v.5" class="sym dark" /><path v-else-if="level === 'bad'" d="M16 14l8 8M24 14l-8 8" class="sym" /><path v-else d="M15 18h10" class="sym" />
        <text v-if="disk.role === 'parity'" x="20" y="72" class="par">P</text>
      </template>
      <text v-else x="20" y="62" class="miss">!</text>
    </svg>
  </component>
</template>

<script setup>
import { computed } from 'vue';
import { LEVEL, diskFacts } from '../lib/disks.js';

const props = defineProps({ disk: { type: Object, default: null }, size: { type: String, default: 'full' } });
const level = computed(() => (props.disk ? props.disk.level || 'unknown' : 'bad'));
const title = computed(() => (props.disk ? [props.disk.dev.split('/').pop(), diskFacts(props.disk), props.disk.role === 'parity' ? 'parity' : '', props.disk.problem || LEVEL[level.value]].filter(Boolean).join(' · ') : 'A disk is missing from this pool'));
</script>

<style scoped>
.bay { display: block; padding: 0; border: 0; background: none; line-height: 0; border-radius: 6px; flex: 0 0 auto; }
button.bay { cursor: pointer; }
.bay.full svg { width: 40px; height: 106px; } .bay.mini svg { width: 24px; height: 63px; }
button.bay:hover .tray { stroke-width: 4; } button.bay:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); outline-offset: 1px; }
.tray { fill: rgba(var(--v-theme-on-surface), 0.1); stroke: rgba(var(--v-theme-on-surface), 0.45); stroke-width: 2.5; }
.tray.ok { stroke: rgb(var(--v-theme-success)); } .tray.warn { stroke: rgb(var(--v-theme-warning)); fill: rgba(var(--v-theme-warning), 0.14); }
.tray.bad { stroke: rgb(var(--v-theme-error)); fill: rgba(var(--v-theme-error), 0.16); }
.tray.gone { fill: transparent; stroke-dasharray: 5 4; }
.vent { stroke: rgba(var(--v-theme-on-surface), 0.28); stroke-width: 2; stroke-linecap: round; fill: none; }
.latch { fill: rgba(var(--v-theme-on-surface), 0.16); stroke: rgba(var(--v-theme-on-surface), 0.45); }
.lamp { fill: #757575; } .lamp.ok { fill: rgb(var(--v-theme-success)); } .lamp.warn { fill: rgb(var(--v-theme-warning)); } .lamp.bad { fill: rgb(var(--v-theme-error)); }
.sym { fill: none; stroke: #fff; stroke-width: 3; stroke-linecap: round; stroke-linejoin: round; } .sym.dark { stroke: #000; }
.par { fill: rgb(var(--v-theme-on-surface)); font-size: 15px; font-weight: 700; text-anchor: middle; }
.miss { fill: rgb(var(--v-theme-error)); font-size: 26px; font-weight: 700; text-anchor: middle; }
</style>
