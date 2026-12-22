<template>
  <div>
    <p class="text-body-2 mb-3">
      The CPU speeds up ("boosts") when it has work to do, which makes it hot. In a cupboard a single busy job can push it past 85 °C.
      Here you can limit the boost. The MOS CPU setting (powersave or performance) is left alone; this adds what it cannot do.
    </p>

    <v-alert v-if="live && live.supported === false" type="info" variant="tonal" density="compact" class="mb-3" data-test="cpu-unsupported">
      This computer does not let the plugin control the CPU speed ({{ live.reason }}).
    </v-alert>
    <template v-else>
      <v-card variant="outlined" class="pa-3 mb-3" data-test="cpu-live">
        <div v-if="live" class="d-flex flex-wrap align-center" style="gap: 4px 16px">
          <span><v-icon size="small">mdi-thermometer</v-icon> <b>{{ live.temperature_c == null ? '?' : live.temperature_c + ' °C' }}</b></span>
          <span>busiest core <b>{{ ghz(live.busiest_core_mhz) }}</b></span>
          <span>boost <b>{{ live.boost === null ? 'not available' : live.boost ? 'on' : 'off' }}</b>, limit <b>{{ ghz(live.cap_mhz) }}</b></span>
          <v-btn size="x-small" variant="text" prepend-icon="mdi-refresh" :loading="busy" data-test="cpu-refresh" @click="refresh">Refresh</v-btn>
        </div>
        <div v-else class="text-body-2">Reading the CPU…</div>
      </v-card>

      <v-switch v-model="s.cpu.enabled" color="primary" density="comfortable" hide-details label="Let this plugin set the CPU boost and energy preference (applied when you save, and at every start)" data-test="cpu-enabled" />

      <div v-if="s.cpu.enabled" class="mt-3">
        <h4 class="mb-1">Boost</h4>
        <v-radio-group v-model="s.cpu.boost" density="compact" hide-details>
          <v-radio value="off" :label="`Off: never faster than the normal speed${base ? ' (about ' + base + ')' : ''}. Coolest.`" data-test="boost-off" />
          <v-radio value="limited" label="Limited: a busy core may speed up to the limit below. Good middle ground." data-test="boost-limited" />
          <v-radio value="on" label="Full: no limit. Fastest, hottest." data-test="boost-on" />
        </v-radio-group>
        <v-text-field v-if="s.cpu.boost === 'limited'" v-model.number="s.cpu.max_mhz" type="number" step="100" min="0" density="compact" class="mt-2" label="Fastest any core may go (MHz)" :hint="capHint" persistent-hint data-test="cpu-cap" />

        <h4 class="mt-4 mb-1">Energy preference</h4>
        <v-select v-model="s.cpu.energy" :items="energyItems" item-title="t" item-value="v" density="compact" hide-details label="How eagerly the CPU speeds up" data-test="cpu-energy" />
        <div class="text-caption mt-1">Turns off the kernel's automatic energy setting so your choice stays. "Leave as it is" changes nothing.</div>
        <div class="text-caption mt-2">The limit applies to every core. A single job moves between cores, so leaving some cores free to boost would only move the heat around.</div>
      </div>
    </template>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import { fetchCpu } from '../status.js';

const props = defineProps({ settings: Object });
const s = props.settings;
const live = ref(null); const busy = ref(false);
const energyItems = [
  { v: 'default', t: 'Leave as it is' }, { v: 'power', t: 'Save the most power' }, { v: 'balance_power', t: 'Lean towards saving power (recommended)' },
  { v: 'balance_performance', t: 'Lean towards speed' }, { v: 'performance', t: 'Always fastest' },
];
const ghz = (mhz) => (mhz ? `${(mhz / 1000).toFixed(1)} GHz` : '?');
const base = computed(() => (live.value && live.value.boost === false && live.value.cap_mhz ? ghz(live.value.cap_mhz) : ''));
const capHint = computed(() => (live.value && live.value.hardware_max_mhz ? `Top speed of this CPU: ${ghz(live.value.hardware_max_mhz)}. Heat rises fast near the top, so a little lower runs much cooler. 0 means no limit.` : 'Heat rises fast near the top speed. 0 means no limit.'));
async function refresh() { busy.value = true; try { live.value = await fetchCpu(); } catch (e) { live.value = { supported: false, reason: String(e.message || e) }; } busy.value = false; }
onMounted(refresh);
</script>
