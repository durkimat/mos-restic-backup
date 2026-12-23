<template>
  <div data-test="hidden-panel">
    <div class="d-flex align-center mt-4 mb-1" style="gap: 4px"><h4>Hidden safeguards</h4><InfoButton label="About hidden safeguards">Things you chose not to see on Home. A safeguard that is switched on cannot be hidden.</InfoButton></div>
    <div v-if="!s.ui.hidden_safeguards.length" class="text-body-2">Nothing is hidden.</div>
    <div v-for="id in s.ui.hidden_safeguards" :key="id" class="d-flex align-center" style="gap: 8px" data-test="hidden-row">
      <span class="flex-grow-1">{{ NAMES[id] || id }}</span><v-btn size="x-small" variant="text" :data-test="'show-' + id" @click="show(id)">Show again</v-btn>
    </div>
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
const props = defineProps({ settings: Object });
const s = props.settings;
s.ui = s.ui || {}; s.ui.hidden_safeguards = s.ui.hidden_safeguards || []; s.ui.snoozed = s.ui.snoozed || {};
const NAMES = { updates: 'App updates', undo: 'Undo points', local: 'Local backup', offsite: 'Off-site copy', disks: 'Disks', cloud: 'Cloud space', network: 'Network', ups: 'UPS', spare: 'Spare boot flash', boot: 'Weekly boot test', flashcopy: 'Off-site flash copy', testrestores: 'Test restores', kit: 'Password check', heat: 'Heat and power' };
const show = (id) => { s.ui.hidden_safeguards = s.ui.hidden_safeguards.filter((x) => x !== id); };
</script>
