<template>
  <div>
    <p class="text-body-2 mb-3">
      Your backups are <b>encrypted</b> with a password before they are stored, so nobody who finds the backup files (including your cloud
      provider) can read them. <b>If this password is lost the backups cannot be opened.</b> Keep a copy in your password manager.
    </p>
    <v-alert v-if="err" type="error" variant="tonal" class="mb-3">{{ err }}</v-alert>

    <template v-if="ctx.password && ctx.password.exists">
      <v-alert type="success" variant="tonal" density="compact" class="mb-3">A password is set ({{ ctx.password.bytes }} characters).</v-alert>
      <div v-if="shown !== null" class="mb-3">
        <v-text-field :model-value="shown" label="Current password" readonly density="compact" append-inner-icon="mdi-content-copy" @click:append-inner="copy(shown)" />
        <v-btn size="small" variant="text" @click="shown = null">Hide</v-btn>
      </div>
      <v-btn v-else size="small" class="mr-2" :loading="busy === 'show'" @click="show">Show password</v-btn>
      <v-btn size="small" variant="outlined" @click="changing = !changing">Change password</v-btn>
    </template>
    <template v-else-if="ctx.password">
      <v-alert type="warning" variant="tonal" density="compact" class="mb-3">No password is set yet. Set one before the first backup.</v-alert>
      <v-btn size="small" @click="changing = true">Set a password</v-btn>
    </template>
    <template v-else-if="ctx.passwordError">
      <v-alert type="info" variant="tonal" density="compact" class="mb-3" data-test="password-unknown">Could not check the password ({{ ctx.passwordError }}).</v-alert>
      <v-btn size="small" variant="outlined" data-test="password-retry" @click="ctx.loadPassword()">Try again</v-btn>
    </template>
    <div v-else class="text-body-2" data-test="password-checking"><v-progress-circular indeterminate size="16" width="2" class="mr-2" />Checking the password…</div>

    <v-card v-if="changing" variant="outlined" class="pa-4 mt-4">
      <h4 class="mb-2">{{ ctx.password && ctx.password.exists ? 'Change the password' : 'Set the password' }}</h4>
      <p v-if="ctx.password && ctx.password.exists" class="text-caption mb-2">
        The new password replaces the old one in every backup location. This takes a moment and nothing is lost. If one location cannot be reached nothing is changed.
      </p>
      <v-text-field v-model="p1" :type="reveal ? 'text' : 'password'" label="New password (at least 12 characters)" density="compact" :append-inner-icon="reveal ? 'mdi-eye-off' : 'mdi-eye'" @click:append-inner="reveal = !reveal" />
      <v-text-field v-model="p2" :type="reveal ? 'text' : 'password'" label="Type it again" density="compact" :error-messages="p2 && p1 !== p2 ? ['The two passwords differ'] : []" />
      <v-btn size="small" variant="tonal" class="mb-3" @click="generate">Generate a strong password for me</v-btn>
      <v-checkbox v-model="saved" density="compact" hide-details label="I have saved this password somewhere safe (a password manager)" />
      <div class="mt-3">
        <v-btn color="primary" size="small" :disabled="!valid" :loading="busy === 'set'" @click="save">Save password</v-btn>
        <v-btn size="small" variant="text" class="ml-2" @click="cancel">Cancel</v-btn>
      </div>
    </v-card>
  </div>
</template>

<script setup>
import { ref, computed, inject } from 'vue';
import { passwordShow, passwordStatus, doAction } from '../status.js';

const ctx = inject('ctx');
const props = defineProps({ settings: Object });
const shown = ref(null); const changing = ref(false); const reveal = ref(false); const busy = ref(''); const err = ref('');
const p1 = ref(''); const p2 = ref(''); const saved = ref(false);
const valid = computed(() => p1.value.length >= 12 && p1.value === p2.value && saved.value);

async function show() { busy.value = 'show'; err.value = ''; try { shown.value = (await passwordShow()).password; } catch (e) { err.value = String(e.message || e); } busy.value = ''; }
async function copy(t) { try { await navigator.clipboard.writeText(t); } catch (e) { /* clipboard may be blocked: the text is visible to copy by hand */ } }
function generate() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
  const a = new Uint32Array(28); crypto.getRandomValues(a);
  const pw = Array.from(a, (n) => chars[n % chars.length]).join('');
  p1.value = pw; p2.value = pw; reveal.value = true;
}
function cancel() { changing.value = false; p1.value = ''; p2.value = ''; saved.value = false; }
async function save() {
  busy.value = 'set'; err.value = '';
  const r = await doAction(props.settings, { type: 'set_password', password: p1.value }, 'Restic backup password', 120000);
  busy.value = '';
  if (r.state === 'ok') { ctx.password = await passwordStatus(); shown.value = null; cancel(); ctx.notify(r.message); }
  else err.value = `The password was not changed: ${r.message}`;
}
</script>
