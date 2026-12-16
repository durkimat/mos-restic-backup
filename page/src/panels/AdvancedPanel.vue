<template>
  <div>
    <p class="text-body-2 mb-3">You normally do not need to change anything here.</p>

    <h4 class="mb-1">Backup program (restic)</h4>
    <div class="text-body-2 mb-2">
      <span v-if="ctx.restic && ctx.restic.installed">Installed: <b>{{ ctx.restic.version }}</b></span>
      <span v-else><v-icon color="warning" size="small">mdi-alert</v-icon> Not installed yet. Install it before the first backup.</span>
    </div>
    <v-btn size="small" :loading="busy" @click="install">{{ ctx.restic && ctx.restic.installed ? 'Update to the latest version' : 'Install' }}</v-btn>
    <div class="text-caption mt-1">Downloads the official restic release and checks its checksum before installing. Needs internet access.</div>
    <v-alert v-if="msg" :type="msgType" variant="tonal" density="compact" class="mt-2">{{ msg }}</v-alert>
    <v-text-field v-model="s.restic_binary" density="compact" class="mt-3" label="Where the program is kept" />

    <h4 class="mt-4 mb-1">Passwords and connections</h4>
    <v-text-field v-model="s.password_file" density="compact" label="File that holds the encryption password" hint="Root-only file on the boot flash. The plugin writes it for you." persistent-hint />
    <v-text-field v-model="s.rclone.binary" density="compact" class="mt-2" label="rclone program" />
    <v-text-field v-model="s.rclone.config" density="compact" label="rclone connections file" />

    <h4 class="mt-4 mb-1">Notifications</h4>
    <v-switch v-model="s.alerts.notify" color="primary" density="compact" hide-details label="Send a MOS notification when something goes wrong" />
    <v-text-field v-model.number="s.alerts.stale_hours" type="number" min="1" density="compact" label="Warn when the last backup is older than (hours)" />

    <h4 class="mt-4 mb-1">Docker app data</h4>
    <v-text-field v-model="s.sources.appdata_dir" density="compact" :label="`Folder (empty = MOS setting: ${ctx.appdata || '?'})`" hint="Every folder inside it is backed up automatically." persistent-hint />

    <h4 class="mt-4 mb-1">Other jobs</h4>
    <v-text-field v-model="s.wait_for_lock.file" density="compact" label="Wait for another job to finish first (its lock file, optional)" />
    <v-text-field v-model.number="s.wait_for_lock.seconds" type="number" min="0" density="compact" label="Longest wait (seconds)" />
    <v-select v-model="s.maintenance_weekday" :items="weekdays" item-title="t" item-value="v" density="compact" label="Weekly clean-up and integrity check on" />
    <v-text-field v-model.number="s.local_check_percent" type="number" min="1" max="100" density="compact" label="Percent of the local backup data to re-check each week" />
  </div>
</template>

<script setup>
import { ref, inject } from 'vue';
import { doAction, resticInfo } from '../status.js';

const props = defineProps({ settings: Object });
const s = props.settings; const ctx = inject('ctx');
const busy = ref(false); const msg = ref(''); const msgType = ref('success');
const weekdays = [{ t: 'Monday', v: 1 }, { t: 'Tuesday', v: 2 }, { t: 'Wednesday', v: 3 }, { t: 'Thursday', v: 4 }, { t: 'Friday', v: 5 }, { t: 'Saturday', v: 6 }, { t: 'Sunday', v: 7 }];
async function install() {
  busy.value = true; msg.value = '';
  const r = await doAction(s, { type: 'install_restic' }, 'Install restic', 300000);
  busy.value = false; msgType.value = r.state === 'ok' ? 'success' : 'error'; msg.value = r.message;
  try { ctx.restic = await resticInfo(); } catch (e) { /* ignore */ }
}
</script>
