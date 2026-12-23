<template>
  <div data-test="worst">
    <p class="text-body-2 mb-3">Pick what happened. The steps below it are built from what this NAS knows about itself, and each step shows whether it has been <b>proven</b> by a test.</p>
    <div class="choices mb-4">
      <button v-for="c in CHOICES" :key="c.id" type="button" class="choice" :class="{ on: what === c.id }" :data-test="'what-' + c.id" @click="what = c.id">
        <v-icon size="28">{{ c.icon }}</v-icon><span>{{ c.label }}</span>
      </button>
    </div>

    <v-card v-if="what === 'app'" class="pa-4" data-test="steps-app">
      <p class="text-body-2">One app can be put back from its newest undo point or backup in a minute or two.</p>
      <v-btn color="primary" variant="flat" class="mt-2" data-test="to-put-back" @click="$emit('section', 'app')">Put an app back</v-btn>
    </v-card>

    <v-card v-else-if="what" class="pa-4" :data-test="'steps-' + what">
      <ol class="steps">
        <li v-for="(s, i) in steps" :key="s.title" class="step">
          <div class="d-flex align-start" style="gap: 10px">
            <span class="num">{{ i + 1 }}</span>
            <div class="flex-grow-1"><b>{{ s.title }}</b><div class="text-body-2">{{ s.text }}</div>
              <div v-if="s.tested" class="text-caption mt-1 d-flex align-center" style="gap: 6px"><v-icon size="14" :color="s.tested.color">{{ s.tested.icon }}</v-icon>{{ s.tested.text }}</div></div>
          </div>
        </li>
      </ol>
      <div class="d-flex flex-wrap mt-3" style="gap: 8px">
        <v-btn size="small" variant="outlined" prepend-icon="mdi-download" data-test="guide-download" @click="download">Download these steps</v-btn>
        <v-btn size="small" variant="outlined" prepend-icon="mdi-printer-outline" @click="print">Print</v-btn>
      </div>
      <div class="text-caption mt-2">This guide is also kept off the NAS, next to the off-site backups (RESTORE-GUIDE.md), so you can read it when the NAS is down.</div>
    </v-card>
  </div>
</template>

<script setup>
import { ref, computed } from 'vue';
import { tests } from '../lib/health.js';
import { ago } from '../status.js';

const props = defineProps({ status: Object });
defineEmits(['section']);
const what = ref('');
const CHOICES = [
  { id: 'app', icon: 'mdi-application-outline', label: 'One app is broken' },
  { id: 'disk', icon: 'mdi-harddisk-remove', label: 'A disk died, the NAS still works' },
  { id: 'pool', icon: 'mdi-database-remove-outline', label: 'A whole pool is gone' },
  { id: 'boot', icon: 'mdi-usb-flash-drive-outline', label: "The NAS won't start" },
  { id: 'all', icon: 'mdi-fire-alert', label: 'Everything is gone' },
];
const s = computed(() => props.status || {});
const plan = computed(() => (s.value.rebuild && s.value.rebuild.plan) || null);
const T = computed(() => Object.fromEntries(tests(s.value).map((t) => [t.id, t])));
// how a step has been proven, from the tests that cover it
function proof(...ids) {
  const l = ids.map((i) => T.value[i]).filter(Boolean);
  if (!l.length) return null;
  const bad = l.find((t) => t.state === 'failed');
  if (bad) return { icon: 'mdi-alert', color: 'warning', text: `${bad.title} failed. Run it again from Restore, Could you recover?.` };
  const ok = l.filter((t) => t.state === 'passed' || t.state === 'old');
  if (ok.length === l.length) return { icon: 'mdi-check-decagram', color: 'success', text: `Tested: ${ok.map((t) => `${t.title.toLowerCase()} ${ago(t.finished, s.value.now)}`).join(', ')}` };
  if (ok.length) return { icon: 'mdi-progress-check', text: `Partly tested: ${ok.map((t) => t.title.toLowerCase()).join(', ')} passed; ${l.filter((t) => !ok.includes(t)).map((t) => t.title.toLowerCase()).join(', ')} not yet.` };
  return { icon: 'mdi-decagram-outline', text: `Not tested yet: ${l.map((t) => t.title.toLowerCase()).join(', ')}.` };
}
const poolNames = computed(() => (plan.value ? plan.value.pools.map((p) => `${p.name} (${p.raid_level || p.type}, ${p.devices} disks${p.min_disk_bytes ? ` of at least ${Math.round(p.min_disk_bytes / 1e9)} GB` : ''})`).join('; ') : 'the pools this NAS had'));
// what to buy or find. With a pool really missing the plan's own steps say it best; while everything is present they would
// say "nothing is needed", which is wrong for someone reading about a disaster, so then describe the pools as they are
const lost = computed(() => !!plan.value && ((plan.value.missing || []).length > 0 || plan.value.pools.some((p) => p.present === false)));
const disks = computed(() => (lost.value ? plan.value.steps.join(' ') : plan.value ? `Empty disks to replace the ones you lost. This NAS had: ${poolNames.value}.` : 'The rebuild plan has not been worked out yet. Do it now, while the NAS is healthy: Restore, Could you recover?, If you had to rebuild, "Work it out now".'));
const steps = computed(() => {
  if (what.value === 'disk') return [
    { title: 'Do not panic', text: 'A pool that keeps two copies carries on with the other disk. Do not remove anything else.', tested: proof('disks') },
    { title: 'Find out which disk', text: 'Open Home and tap "Disks and pools": it shows which pool has a disk missing.' },
    { title: 'Fit a new disk', text: 'It must be at least as big as the one it replaces. Fit it empty.', tested: proof('pool') },
    { title: 'Replace it in MOS', text: 'In MOS, open Storage, choose the pool, and replace the missing disk with the new one. MOS copies the data across; it takes hours but the NAS stays usable. We cannot do this step for you because it erases disks.' },
  ];
  if (what.value === 'pool') return [
    { title: 'Check your backups are intact', text: 'Your copies are in the places listed under Settings, Where backups are kept. Do not reformat anything.' },
    { title: 'Get the disks', text: disks.value, tested: proof('pool') },
    { title: 'Make the pool in MOS', text: `In the MOS web page, create the pool you lost again, with the same name: ${poolNames.value}. MOS does this step because it erases disks.`, tested: proof('pool') },
    { title: 'Restore on start', text: `Create the file ${(s.value.auto_restore && s.value.auto_restore.flag_file) || '/boot/config/mos-restic-backup/RESTORE_ON_BOOT'} and restart. The NAS waits for the pool, restores the apps and their data from the backup, and starts them.`, tested: proof('apps', 'pool') },
    { title: 'Check your apps', text: 'Open Apps and check that each one is running.', tested: proof('apps') },
  ];
  if (what.value === 'boot') return [
    { title: 'Restart and open the boot menu', text: 'Choose the spare stick (MOS_BACKUP). The NAS starts as it was at the last sync.', tested: proof('compare', 'boot') },
    { title: 'No spare stick?', text: 'Build a new boot stick from the encrypted off-site copy of the boot flash. You will need your backup password.', tested: proof('bundle') },
    { title: 'Make a new spare', text: 'When the NAS is running again, set up a new spare stick under Settings, Boot flash, so the safety net is back.' },
  ];
  if (what.value === 'all') return [
    { title: 'Get the hardware', text: disks.value, tested: proof('pool') },
    { title: 'Make a boot stick', text: 'Use your spare stick if you still have it. Otherwise build one from the encrypted off-site copy of the boot flash.', tested: proof('compare', 'bundle') },
    { title: 'Find your password', text: 'Everything off-site is encrypted. You need your backup password from your password manager. Check it works any time before you need it: Restore, Could you recover?.', tested: proof('kit') },
    { title: 'Make the pools in MOS', text: `Create ${poolNames.value}. MOS does this step because it erases disks.`, tested: proof('pool') },
    { title: 'Restore on start', text: `Create the file ${(s.value.auto_restore && s.value.auto_restore.flag_file) || '/boot/config/mos-restic-backup/RESTORE_ON_BOOT'} and restart. The NAS waits for the pools, restores the apps and their data from the off-site copy, and starts them.`, tested: proof('offsite') },
    { title: 'Check your apps', text: 'Open Apps and check that each one is running.', tested: proof('apps') },
  ];
  return [];
});
const text = () => `${CHOICES.find((c) => c.id === what.value).label}\n\n${steps.value.map((x, i) => `${i + 1}. ${x.title}\n   ${x.text}`).join('\n\n')}\n`;
function download() { const url = URL.createObjectURL(new Blob([text()], { type: 'text/plain' })); const a = document.createElement('a'); a.href = url; a.download = `recovery-steps-${what.value}.txt`; document.body.appendChild(a); a.click(); a.remove(); URL.revokeObjectURL(url); }
function print() { try { window.print(); } catch (e) { /* no printer */ } }
</script>

<style scoped>
.choices { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 8px; }
.choice { display: flex; flex-direction: column; align-items: center; gap: 6px; padding: 14px 8px; min-height: 96px; text-align: center; border: 1px solid rgba(var(--v-border-color), 0.4); border-radius: 12px; background: rgb(var(--v-theme-surface)); color: inherit; cursor: pointer; font: inherit; font-size: 13px; }
.choice.on, .choice:hover, .choice:focus-visible { border-color: rgb(var(--v-theme-primary)); background: rgba(var(--v-theme-primary), 0.08); outline: none; }
.steps { list-style: none; padding: 0; }
.step { padding: 10px 0; border-top: 1px solid rgba(var(--v-border-color), 0.15); }
.step:first-child { border-top: 0; }
.num { width: 26px; height: 26px; border-radius: 50%; background: rgba(var(--v-theme-primary), 0.14); color: rgb(var(--v-theme-primary)); display: inline-flex; align-items: center; justify-content: center; font-weight: 700; flex: none; }
</style>
