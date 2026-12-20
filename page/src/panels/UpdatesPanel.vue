<template>
  <div data-test="updates-panel">
    <p class="text-body-2 mb-3">Before an app is updated its data is snapshotted and its old version is kept, so a bad update can be undone with one tap. You update apps from the Apps tab; these settings are for the automatic part.</p>
    <v-switch v-model="s.updates.enabled" color="primary" density="compact" hide-details label="Look for app updates every day and tell me" data-test="set-updates-enabled" />
    <div class="text-caption ml-12 mb-2">{{ s.updates.enabled ? 'Runs every day at the time under Schedules. Apps set to "update automatically" are updated in the same run, one at a time, each with a snapshot first.' : 'Off. Nothing runs by itself; you can still check and update by hand from the Apps tab.' }}</div>
    <v-switch v-model="s.updates.auto_rollback" color="primary" density="compact" hide-details label="Undo an automatic update by itself if the app does not start properly" data-test="set-updates-rollback" />
    <div class="text-caption ml-12 mb-2">The app goes back to the old version and its data as it was before the update. That version is not tried again until a newer one appears.</div>
    <v-switch v-model="s.updates.notify" color="primary" density="compact" hide-details label="Send me a MOS notification about updates" data-test="set-updates-notify" />
    <div class="text-caption ml-12 mb-2">Once for each new version, and for every automatic update or undo.</div>
    <v-select v-model="s.updates.default_mode" :items="modes" density="compact" hide-details label="For an app I have not chosen anything for" data-test="set-updates-mode" />
  </div>
</template>

<script setup>
const props = defineProps({ settings: Object });
const s = props.settings;
s.updates = s.updates || {};
if (s.updates.enabled === undefined) s.updates.enabled = false;
if (s.updates.auto_rollback === undefined) s.updates.auto_rollback = true;
if (s.updates.notify === undefined) s.updates.notify = true;
if (!s.updates.default_mode) s.updates.default_mode = 'notify';
const modes = [{ value: 'notify', title: 'Tell me only' }, { value: 'auto', title: 'Update automatically' }, { value: 'pinned', title: 'Never (stay on this version)' }];
</script>
