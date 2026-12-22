<template>
  <div data-test="updates-panel">
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="s.updates.enabled" color="primary" density="compact" hide-details label="Look for app updates every day and tell me" data-test="set-updates-enabled" /></div>
      <InfoButton label="About daily checks">Runs every day at the time set below. Apps set to &quot;update automatically&quot; are updated in the same run, one at a time, each with a snapshot first. When off, you can still check and update by hand from the Apps tab.</InfoButton>
    </div>
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="s.updates.auto_rollback" color="primary" density="compact" hide-details label="Undo an automatic update by itself if the app does not start properly" data-test="set-updates-rollback" /></div>
      <InfoButton label="About undoing updates">The app goes back to the old version and its data as it was before the update. That version is not tried again until a newer one appears.</InfoButton>
    </div>
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="s.updates.notify" color="primary" density="compact" hide-details label="Send me a MOS notification about updates" data-test="set-updates-notify" /></div>
      <InfoButton label="About update notifications">Once for each new version, and for every automatic update or undo.</InfoButton>
    </div>
    <v-select v-model="s.updates.default_mode" :items="modes" density="compact" hide-details label="For an app I have not chosen anything for" data-test="set-updates-mode" />
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
const props = defineProps({ settings: Object });
const s = props.settings;
s.updates = s.updates || {};
if (s.updates.enabled === undefined) s.updates.enabled = false;
if (s.updates.auto_rollback === undefined) s.updates.auto_rollback = true;
if (s.updates.notify === undefined) s.updates.notify = true;
if (!s.updates.default_mode) s.updates.default_mode = 'notify';
const modes = [{ value: 'notify', title: 'Tell me only' }, { value: 'auto', title: 'Update automatically' }, { value: 'pinned', title: 'Never (stay on this version)' }];
</script>
