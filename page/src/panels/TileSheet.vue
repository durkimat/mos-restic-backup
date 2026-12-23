<template>
  <component :is="xs ? VBottomSheet : VDialog" :model-value="!!tile" max-width="460" @update:model-value="$emit('close')">
    <v-card v-if="tile" class="pa-4" data-test="tile-sheet">
      <div class="d-flex align-center mb-2" style="gap: 8px"><v-icon>{{ tile.icon }}</v-icon><strong class="flex-grow-1">{{ tile.label }}</strong>
        <v-chip v-if="tile.use && tile.badge" size="x-small" variant="tonal" :color="BADGE[tile.badge].color">{{ BADGE[tile.badge].text }}</v-chip><v-chip v-else size="x-small" variant="tonal">{{ tile.id === 'boot' ? 'Not scheduled' : 'Not in use' }}</v-chip></div>
      <div v-for="l in tile.lines" :key="l" class="text-body-2 mb-1">{{ l }}</div>
      <v-card-actions class="px-0"><v-btn v-if="!tile.use" variant="text" size="small" data-test="tile-hide" @click="$emit('hide', tile.id)">Don't show this</v-btn><v-spacer /><v-btn variant="text" @click="$emit('close')">Close</v-btn>
        <v-btn v-if="tile.link" color="primary" variant="tonal" data-test="tile-open" @click="$emit('go', tile.link)">{{ !tile.use && tile.off ? tile.off : 'Open' }}</v-btn></v-card-actions>
    </v-card>
  </component>
</template>

<script setup>
import { useDisplay } from 'vuetify';
import { VBottomSheet, VDialog } from 'vuetify/components';
import { BADGE } from '../lib/badges.js';

defineProps({ tile: Object });
defineEmits(['close', 'go', 'hide']);
const { xs } = useDisplay();
</script>
