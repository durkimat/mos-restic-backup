<template>
  <div>

    <div class="d-flex align-center mb-1" style="gap: 4px"><h4>Second boot flash</h4><InfoButton label="About the second boot flash">A spare USB stick kept inside the NAS, updated every day, that can start the NAS if the main one fails. Set your BIOS to boot the main flash first and this one second.</InfoButton></div>
    <template v-if="s.second_flash.serial">
      <v-alert type="success" variant="tonal" density="compact" class="mb-2">
        A second boot flash is set up ({{ diskText(s.second_flash.serial) }}). Last update: {{ lastSync }}.
      </v-alert>
      <v-alert v-if="restartNote" type="warning" variant="tonal" density="compact" class="mb-2" data-test="restart-note">
        <b>Restart the NAS once.</b> The firmware only learns about a new spare flash at the next start. Until then the boot test cannot begin and the spare cannot take over on its own.
      </v-alert>
      <v-switch v-model="s.second_flash.enabled" color="primary" density="compact" hide-details label="Keep it updated automatically" />
      <v-btn size="small" class="mr-2 mt-2" :loading="busy === 'run_flash_sync'" @click="syncNow">Update it now</v-btn>
      <v-btn size="small" variant="outlined" color="error" class="mt-2" @click="removeOpen = true">Remove…</v-btn>
    </template>
    <template v-else>
      <v-btn size="small" @click="setupOpen = true">Set up a second boot flash…</v-btn>
    </template>

    <div class="d-flex align-center mt-6 mb-1" style="gap: 4px"><h4>Boot flash bundle (off-site)</h4><InfoButton label="About the boot flash bundle">If the NAS is lost completely, this lets you build a new boot flash with all your settings. It uses your encryption password and is about 1 GB each time. Needs an off-site location.</InfoButton></div>
    <v-switch v-model="s.flash_bundle.enabled" color="primary" density="compact" hide-details label="Store an encrypted copy of the boot flash off-site" />
    <v-text-field v-if="s.flash_bundle.enabled" v-model.number="s.flash_bundle.keep" type="number" min="1" density="compact" label="How many bundles to keep" />

    <template v-if="s.second_flash.enabled">
      <div class="d-flex align-center mt-4 mb-1" style="gap: 4px"><h4>Weekly boot test of the spare flash</h4><InfoButton label="About the boot test">Every Saturday morning the NAS starts from the spare flash, checks itself and returns to the main flash, which proves the spare would really take over. It waits while the library copy is running. You start the very first test from Restore, Could you recover?; the weekly ones follow once that has passed.</InfoButton></div>
      <v-switch v-model="s.boot_test.enabled" color="primary" density="compact" hide-details label="Boot-test the spare flash every week" data-test="boot-test-enabled" />
      <div class="text-caption mb-2">The NAS is unavailable for about 10 minutes and restarts twice.</div>
    </template>
    <!-- set up -->
    <v-dialog v-model="setupOpen" max-width="560">
      <v-card>
        <v-card-title>Set up a second boot flash</v-card-title>
        <v-card-text>
          <v-alert type="warning" variant="tonal" class="mb-3"><b>Everything on the USB stick you choose will be erased.</b> Insert a spare stick first. The current boot flash cannot be chosen.</v-alert>
          <v-select v-model="pick" :items="diskItems" item-title="t" item-value="v" label="Which USB stick? *" :hint="pickHint" persistent-hint />
          <v-text-field v-if="pick" v-model="confirm" class="mt-3" density="compact" :label="`To confirm, type its serial number: ${pick}`" />
          <v-alert v-if="err" type="error" variant="tonal" class="mt-3">{{ err }}</v-alert>
          <v-progress-linear v-if="busy === 'create'" indeterminate class="mt-3" />
          <div v-if="busy === 'create'" class="text-caption mt-1">Copying and checking. This takes several minutes: please keep this page open.</div>
        </v-card-text>
        <v-card-actions><v-spacer /><v-btn variant="text" :disabled="busy === 'create'" @click="setupOpen = false">Cancel</v-btn>
          <v-btn color="error" :disabled="!pick || confirm !== pick || busy === 'create'" @click="create">Erase it and set it up</v-btn></v-card-actions>
      </v-card>
    </v-dialog>

    <!-- remove -->
    <v-dialog v-model="removeOpen" max-width="560">
      <v-card>
        <v-card-title>Remove the second boot flash</v-card-title>
        <v-card-text>
          <v-radio-group v-model="removeMode">
            <v-radio value="stop" label="Stop updating it (the stick is left as it is)" />
            <v-radio value="erase" label="Stop updating it AND erase the stick" />
          </v-radio-group>
          <template v-if="removeMode === 'erase'">
            <v-alert type="warning" variant="tonal" class="mb-2">The stick will be erased and can no longer start the NAS.</v-alert>
            <v-text-field v-model="confirm" density="compact" :label="`To confirm, type its serial number: ${s.second_flash.serial}`" />
          </template>
          <v-alert v-if="err" type="error" variant="tonal" class="mt-3">{{ err }}</v-alert>
        </v-card-text>
        <v-card-actions><v-spacer /><v-btn variant="text" @click="removeOpen = false">Cancel</v-btn>
          <v-btn color="error" :disabled="removeMode === 'erase' && confirm !== s.second_flash.serial" :loading="busy === 'remove'" @click="remove">Remove</v-btn></v-card-actions>
      </v-card>
    </v-dialog>
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
import { ref, computed, inject } from 'vue';
import { doAction, runAction, fetchDisks, fmtTime } from '../status.js';
import { fmtBytes } from '../lib/format.js';

const props = defineProps({ settings: Object });
const s = props.settings; const ctx = inject('ctx');
s.boot_test = s.boot_test || { enabled: false };
const restartNote = ref(false); const setupOpen = ref(false); const removeOpen = ref(false); const pick = ref(''); const confirm = ref(''); const err = ref(''); const busy = ref(''); const removeMode = ref('stop');
const disks = computed(() => ctx.disks || []);
const needed = computed(() => Math.max((ctx.bootUsed || 0) * 1.5, 4294967296));
const diskItems = computed(() => disks.value.map((d) => ({
  v: d.serial,
  t: `${d.model} ${d.serial}, ${fmtBytes(d.size)}${d.labels.length ? ' [' + d.labels.join(', ') + ']' : ''}${d.is_boot ? ' (current boot flash)' : d.size < needed.value ? ' (too small)' : d.mounted ? ' (in use)' : ''}`,
  props: { disabled: d.is_boot || d.size < needed.value || d.mounted },
})));
const pickHint = computed(() => `The stick must hold at least ${fmtBytes(needed.value)} (the boot flash uses ${fmtBytes(ctx.bootUsed || 0)}). 16 GB or more is recommended.`);
const diskText = (ser) => { const d = disks.value.find((x) => x.serial === ser); return d ? `${d.model}, ${fmtBytes(d.size)}, serial ${ser}` : `serial ${ser}, not currently connected`; };
const lastSync = computed(() => fmtTime(ctx.status && ctx.status.flash && ctx.status.flash.sync && ctx.status.flash.sync.finished));

async function refreshDisks() { try { const r = await fetchDisks(); ctx.disks = r.disks; ctx.bootUsed = r.boot_used_bytes; } catch (e) { /* ignore */ } }
async function create() {
  busy.value = 'create'; err.value = '';
  const r = await doAction(s, { type: 'create_second_flash', serial: pick.value, confirm: confirm.value }, 'Second boot flash', 1200000);
  busy.value = '';
  if (r.state === 'ok') { s.second_flash.serial = pick.value; s.second_flash.enabled = true; s.second_flash.label = 'MOS_BACKUP'; restartNote.value = true; setupOpen.value = false; confirm.value = ''; await refreshDisks(); ctx.notify(r.message); }
  else err.value = r.message;
}
async function remove() {
  busy.value = 'remove'; err.value = '';
  const r = await doAction(s, { type: 'remove_second_flash', mode: removeMode.value, serial: s.second_flash.serial, confirm: confirm.value }, 'Remove second boot flash', 120000);
  busy.value = '';
  if (r.state === 'ok') { s.second_flash.enabled = false; if (removeMode.value === 'erase') s.second_flash.serial = ''; removeOpen.value = false; confirm.value = ''; await refreshDisks(); ctx.notify(r.message); }
  else err.value = r.message;
}
async function syncNow() { busy.value = 'run_flash_sync'; try { await runAction('run_flash_sync', 'Boot flash sync'); } catch (e) { /* shown by MOS */ } setTimeout(() => { busy.value = ''; }, 3000); }
refreshDisks();
</script>
