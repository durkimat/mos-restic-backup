<template>
  <div>

    <div class="d-flex align-center mb-1" style="gap: 4px"><h4>Backup program (restic)</h4><InfoButton label="About installing restic">Downloads the official restic release and checks its checksum before installing. Needs internet access.</InfoButton></div>
    <div class="text-body-2 mb-2">
      <span v-if="ctx.restic && ctx.restic.installed">Installed: <b :title="ctx.restic.version">{{ String(ctx.restic.version).split(' ').slice(0, 2).join(' ') }}</b></span>
      <span v-else><v-icon color="warning" size="small">mdi-alert</v-icon> Not installed yet. Install it before the first backup.</span>
    </div>
    <v-btn size="small" :loading="busy" @click="install">{{ ctx.restic && ctx.restic.installed ? 'Update to the latest version' : 'Install' }}</v-btn>
    <v-alert v-if="msg" :type="msgType" variant="tonal" density="compact" class="mt-2">{{ msg }}</v-alert>
    <v-text-field v-model="s.restic_binary" density="compact" class="mt-3" label="Where the program is kept" />

    <h4 class="mt-4 mb-1">Passwords and connections</h4>
    <v-text-field v-model="s.password_file" density="compact" label="File that holds the encryption password" hint="Root-only file on the boot flash. The plugin writes it for you." />
    <v-text-field v-model="s.rclone.binary" density="compact" class="mt-2" label="rclone program" />
    <v-text-field v-model="s.rclone.config" density="compact" label="rclone connections file" />

    <HiddenPanel :settings="s" />
    <h4 class="mt-4 mb-1">Notifications</h4>
    <v-switch v-model="s.alerts.notify" color="primary" density="compact" hide-details label="Send a MOS notification when something goes wrong" />
    <v-text-field v-model.number="s.alerts.stale_hours" type="number" min="1" density="compact" label="Warn when the last backup is older than (hours)" />

    <h4 class="mt-4 mb-1">Docker app data</h4>
    <v-text-field v-model="s.sources.appdata_dir" density="compact" :label="`Folder (empty = MOS setting: ${ctx.appdata || '?'})`" hint="Every folder inside it is backed up automatically." />

    <div class="d-flex align-center mt-4 mb-1" style="gap: 4px"><h4>Settings file</h4><InfoButton label="About the settings file">Save your choices to a file, or load them on another NAS. The file has no passwords or cloud logins. Loading a file only fills in this page: nothing changes until you press Save and apply.</InfoButton></div>
    <v-btn size="small" variant="outlined" class="mr-2 mb-2" prepend-icon="mdi-download-outline" data-test="export" @click="exportFile">Save settings to a file</v-btn>
    <v-btn size="small" variant="outlined" class="mb-2" prepend-icon="mdi-upload-outline" data-test="import" @click="fileInput.click()">Load settings from a file</v-btn>
    <input ref="fileInput" type="file" accept=".json,application/json" style="display: none" data-test="file" @change="onFile" />
    <v-alert v-if="fileMsg" :type="fileOk ? 'success' : 'error'" variant="tonal" density="compact" class="mt-2"><div>{{ fileMsg }}</div><ul v-if="fileNotes.length" class="pl-4"><li v-for="n in fileNotes" :key="n">{{ n }}</li></ul></v-alert>

    <h4 class="mt-4 mb-1">Other jobs</h4>
    <v-text-field v-model="s.wait_for_lock.file" density="compact" label="Lock file to wait for" hint="Optional: another job that must finish first" persistent-hint />
    <v-text-field v-model.number="s.wait_for_lock.seconds" type="number" min="0" density="compact" label="Longest wait (seconds)" />
    <v-select v-model="s.maintenance_weekday" :items="weekdays" item-title="t" item-value="v" density="compact" label="Weekly clean-up and integrity check on" />
    <v-text-field v-model.number="s.local_check_percent" type="number" min="1" max="100" density="compact" label="Weekly re-check (%)" hint="How much of the local backup data is read again" persistent-hint />
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
import { ref, inject } from 'vue';
import { doAction, resticInfo } from '../status.js';
import { exportSettings, parseSettingsFile } from '../lib/model.js';
import HiddenPanel from './HiddenPanel.vue';

const props = defineProps({ settings: Object });
const emit = defineEmits(['import-settings']);
const fileInput = ref(null); const fileMsg = ref(''); const fileOk = ref(true); const fileNotes = ref([]);
const s = props.settings; const ctx = inject('ctx');
const busy = ref(false); const msg = ref(''); const msgType = ref('success');
const weekdays = [{ t: 'Monday', v: 1 }, { t: 'Tuesday', v: 2 }, { t: 'Wednesday', v: 3 }, { t: 'Thursday', v: 4 }, { t: 'Friday', v: 5 }, { t: 'Saturday', v: 6 }, { t: 'Sunday', v: 7 }];
function exportFile() {
  const blob = new Blob([JSON.stringify(exportSettings(s), null, 2)], { type: 'application/json' });
  const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'mos-restic-backup-settings.json'; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
async function onFile(ev) {
  const f = ev.target.files && ev.target.files[0]; if (!f) return;
  const r = parseSettingsFile(await f.text()); ev.target.value = '';
  fileOk.value = r.ok; fileNotes.value = r.notes || [];
  if (!r.ok) { fileMsg.value = r.error; return; }
  emit('import-settings', r.settings); fileMsg.value = 'Loaded. Look through the other sections, then press Save and apply.';
}
async function install() {
  busy.value = true; msg.value = '';
  const r = await doAction(s, { type: 'install_restic' }, 'Install restic', 300000);
  busy.value = false; msgType.value = r.state === 'ok' ? 'success' : 'error'; msg.value = r.message;
  try { ctx.restic = await resticInfo(); } catch (e) { /* ignore */ }
}
</script>
