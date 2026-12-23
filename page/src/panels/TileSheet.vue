<template>
  <component :is="xs ? VBottomSheet : VDialog" :model-value="!!tile" max-width="460" @update:model-value="$emit('close')">
    <v-card v-if="tile" class="pa-4" data-test="tile-sheet">
      <div class="d-flex align-center mb-2" style="gap: 8px"><v-icon>{{ tile.icon }}</v-icon><strong class="flex-grow-1">{{ tile.label }}</strong>
        <v-chip v-if="tile.use && tile.badge" size="x-small" variant="tonal" :color="BADGE[tile.badge].color">{{ BADGE[tile.badge].text }}</v-chip><v-chip v-else-if="!tile.use" size="x-small" variant="tonal">{{ tile.id === 'boot' ? 'Not scheduled' : 'Not in use' }}</v-chip></div>
      <div v-if="tile.groups" class="d-flex flex-wrap mb-3" style="gap: 12px 24px" data-test="tile-trays">
        <div v-for="g in tile.groups" :key="g.key"><div class="d-flex flex-wrap mb-1" style="gap: 6px"><DriveTray v-for="d in shown(g)" :key="d.dev" :disk="d" size="mini" @click="$emit('go', tile.link)" /><DriveTray v-for="m in g.missing" :key="'m' + m" size="mini" /></div><div class="text-caption">{{ g.label }}<template v-if="shown(g).length < g.fitted"> · {{ g.fitted - shown(g).length }} more healthy</template></div></div>
      </div>
      <div v-for="l in tile.lines" :key="l" class="text-body-2 mb-1">{{ l }}</div>
      <v-card-actions class="px-0"><v-btn v-if="!tile.use" variant="text" size="small" data-test="tile-hide" @click="$emit('hide', tile.id)">Don't show this</v-btn><v-spacer /><v-btn variant="text" @click="$emit('close')">Close</v-btn>
        <v-btn v-if="tile.link" color="primary" variant="tonal" data-test="tile-open" @click="$emit('go', tile.link)">{{ !tile.use && tile.off ? tile.off : 'Open' }}</v-btn></v-card-actions>
    </v-card>
  </component>
</template>

<script setup>
import DriveTray from './DriveTray.vue';
import { useDisplay } from 'vuetify';
import { VBottomSheet, VDialog } from 'vuetify/components';
import { BADGE } from '../lib/badges.js';

defineProps({ tile: Object });
defineEmits(['close', 'go', 'hide']);
const { xs } = useDisplay();
// a very large pool shows only its troubled disks here; the disk page lists them all
const shown = (g) => (g.disks.length <= 24 ? g.disks : g.disks.filter((d) => d.level !== 'ok'));
</script>
