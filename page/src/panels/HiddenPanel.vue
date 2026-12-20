<template>
  <div data-test="hidden-panel">
    <h4 class="mt-4 mb-1">Hidden safeguards</h4>
    <div class="text-caption mb-2">Things you chose not to see on Home. A safeguard that is switched on cannot be hidden.</div>
    <div v-if="!s.ui.hidden_safeguards.length" class="text-body-2">Nothing is hidden.</div>
    <div v-for="id in s.ui.hidden_safeguards" :key="id" class="d-flex align-center" style="gap: 8px" data-test="hidden-row">
      <span class="flex-grow-1">{{ NAMES[id] || id }}</span><v-btn size="x-small" variant="text" :data-test="'show-' + id" @click="show(id)">Show again</v-btn>
    </div>
  </div>
</template>

<script setup>
const props = defineProps({ settings: Object });
const s = props.settings;
s.ui = s.ui || {}; s.ui.hidden_safeguards = s.ui.hidden_safeguards || []; s.ui.snoozed = s.ui.snoozed || {};
const NAMES = { updates: 'App updates', undo: 'Undo points', local: 'Local backup', offsite: 'Off-site copy', disks: 'Mirrored disks', spare: 'Spare boot flash', boot: 'Weekly boot test', flashcopy: 'Off-site flash copy', testrestores: 'Test restores', kit: 'Password check', heat: 'Heat and power' };
const show = (id) => { s.ui.hidden_safeguards = s.ui.hidden_safeguards.filter((x) => x !== id); };
</script>
