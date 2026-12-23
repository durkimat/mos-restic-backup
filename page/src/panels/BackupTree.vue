<template>
  <div>
  <v-alert v-if="msg" type="info" variant="tonal" density="compact" closable class="mb-2" data-test="tree-msg" @click:close="msg = ''">
    {{ msg }} <a v-if="msgLink" class="tree-link" href="#" @click.prevent="$emit('jump', msgLink)">{{ linkText(msgLink) }}</a>
  </v-alert>
  <div class="tree" data-test="tree">
    <div v-for="r in rows" :key="r.path" class="tree-row" :class="['st-' + r.c.state, { 'is-root': r.depth === 0 }]" data-test="tree-row" :data-state="r.c.state"
         :style="{ paddingLeft: Math.min(r.depth, 4) * 14 + 4 + 'px' }">
      <button v-if="r.expandable" class="tree-chev" type="button" :aria-label="(open[r.path] ? 'Close ' : 'Open ') + r.name" :aria-expanded="!!open[r.path]" @click="toggle(r.path)">
        <v-icon size="small">{{ open[r.path] ? 'mdi-chevron-down' : 'mdi-chevron-right' }}</v-icon>
      </button>
      <span v-else class="tree-chev" />
      <button class="tree-state" type="button" role="checkbox" :aria-checked="ariaChecked(r.c)" :aria-label="`${r.name}: ${stateText(r.c)}`" data-test="tree-tick" @click="onTick(r)">
        <v-icon size="small" :color="stateColor(r.c)">{{ stateIcon(r.c) }}</v-icon>
      </button>
      <div class="tree-main">
        <div class="tree-name"><span :class="{ struck: r.c.state === 'left-out' }">{{ r.name }}</span>
          <v-icon v-if="r.c.state === 'managed' || r.c.state === 'managed-off'" size="x-small" class="ml-1" title="Managed in another section">mdi-lock-outline</v-icon></div>
        <div v-if="note(r)" class="tree-note text-caption" data-test="tree-note">{{ note(r) }}
          <a v-if="r.c.link" class="tree-link" href="#" @click.prevent="$emit('jump', r.c.link)">{{ linkText(r.c.link) }}</a></div>
      </div>
      <span class="tree-size" :class="{ dim: r.bytes == null }">{{ sizeText(r) }}</span>
    </div>
    <div v-if="loadingAny" class="text-caption pa-2" data-test="tree-loading">Looking…</div>
    <div v-if="errors.length" class="text-caption text-error pa-2">{{ errors.join(' ') }}</div>
  </div>
  <v-dialog v-model="ask.open" max-width="460" :fullscreen="xs">
    <v-card>
      <v-card-title class="text-wrap">Leave this out of the backup?</v-card-title>
      <v-card-text>
        <code class="path">{{ ask.path }}</code>
        <p class="text-body-2 mt-2 mb-3">It will not be protected. Please note why, so you remember later. The reason is saved with the setting.</p>
        <v-text-field v-model="ask.reason" label="Why is it left out? *" density="compact" autofocus hide-details data-test="tree-reason" @keyup.enter="confirmAsk" />
      </v-card-text>
      <v-card-actions><v-spacer /><v-btn @click="ask.open = false">Cancel</v-btn><v-btn color="primary" variant="flat" :disabled="!ask.reason.trim()" data-test="tree-reason-ok" @click="confirmAsk">Leave it out</v-btn></v-card-actions>
    </v-card>
  </v-dialog>
  </div>
</template>

<script setup>
import { reactive, ref, computed, inject, onMounted } from 'vue';
import { useDisplay } from 'vuetify';
import { fetchTree, doAction } from '../status.js';
import { classify, editFor, applyEdit } from '../lib/tree.js';
import { fmtBytes } from '../lib/format.js';

const props = defineProps({ settings: Object });
defineEmits(['jump']);
const ctx = inject('ctx');
const s = props.settings;
const open = reactive({}); const kids = reactive({});
const { xs } = useDisplay();
const msg = ref(''); const msgLink = ref('');
const ask = reactive({ open: false, path: '', edit: null, reason: '' });

const exList = computed(() => (s.sources.excludes || []).map((e) => (typeof e === 'string' ? { pattern: e, reason: '' } : e)));
const known = computed(() => Object.values(kids).flatMap((k) => (k.dirs || []).map((d) => d.path)));
const rule = computed(() => ({ boot: s.sources.include_boot, dockerState: s.sources.include_docker_state, appdata: ctx.appdata, appSkip: s.sources.appdata_skip || [], extras: s.sources.extra_paths || [], excludes: exList.value, known: known.value }));
const sizeItems = computed(() => (ctx.sizes && ctx.sizes.items) || []);
const itemBytes = (p) => { const i = sizeItems.value.find((x) => x.path === p); return i ? i.bytes : null; };

const roots = computed(() => [
  ...(ctx.pools || []).map((p) => ({ path: p.mount, name: p.name, net: /^(fuse|nfs|cifs|smb)/.test(p.fstype), pool: true, bytes: /^(fuse|nfs|cifs|smb)/.test(p.fstype) ? null : p.size - p.free })),
  { path: '/boot', name: 'Boot flash and MOS settings', leaf: true, bytes: itemBytes('/boot') },
  { path: '/var/lib/docker/mos', name: 'MOS Docker state', leaf: true, bytes: itemBytes('/var/lib/docker/mos') },
]);
const lookup = (p, fallback) => { const t = itemBytes(p); return t != null ? t : fallback; };

function addRows(out, node, depth) {
  const c = classify(node.path, rule.value);
  const k = kids[node.path];
  out.push({ path: node.path, name: node.name, depth, c, net: !!node.net, bytes: lookup(node.path, node.bytes), measuring: !!(kids[node.path] && kids[node.path].measuring), expandable: !node.leaf && !node.net, pool: !!node.pool });
  if (open[node.path] && k && k.dirs) k.dirs.forEach((d) => addRows(out, d, depth + 1));
}
const rows = computed(() => { const out = []; roots.value.forEach((r) => addRows(out, r, 0)); return out; });
const loadingAny = computed(() => Object.values(kids).some((k) => k.loading));
const errors = computed(() => Object.values(kids).filter((k) => k.error).map((k) => k.error));

const ariaChecked = (c) => (['included', 'managed', 'contains'].includes(c.state) && !c.partly ? 'true' : ['partly', 'contains'].includes(c.state) || c.partly ? 'mixed' : 'false');
function onTick(r) {
  msg.value = ''; msgLink.value = '';
  const e = editFor(r.path, rule.value, { net: r.net });
  if (e.kind === 'blocked') { msg.value = e.message; msgLink.value = e.link || ''; return; }
  if (e.kind === 'untick-inside') { Object.assign(ask, { open: true, path: r.path, edit: e, reason: '' }); return; }
  commit(r.path, e, '');
}
function commit(path, e, reason) {
  const out = applyEdit(s, path, e, reason);
  if (out.nested) msg.value = `Added. ${out.nested} folder(s) inside it were already in the list and are now covered by this one.`;
}
function confirmAsk() { if (!ask.reason.trim()) return; commit(ask.path, ask.edit, ask.reason); ask.open = false; }
const stateText = (c) => ({ included: 'In the backup', partly: 'Partly in the backup', 'left-out': 'Left out', none: 'Not covered', managed: 'In the backup (managed elsewhere)', 'managed-off': 'Not in the backup (managed elsewhere)', contains: 'Contains folders that are backed up' }[c.state]);
const stateIcon = (c) => ({ included: 'mdi-checkbox-marked', partly: 'mdi-minus-box', 'left-out': 'mdi-close-box-outline', none: 'mdi-checkbox-blank-outline', managed: c.partly ? 'mdi-minus-box' : 'mdi-checkbox-marked', 'managed-off': 'mdi-checkbox-blank-outline', contains: 'mdi-minus-box-outline' }[c.state]);
const stateColor = (c) => ({ included: 'primary', partly: 'primary', 'left-out': 'warning', managed: 'grey', 'managed-off': 'grey', contains: 'primary' }[c.state]);
const linkText = (l) => ({ boot: 'Change below', docker: 'Change below', apps: 'Change in App data' }[l]);
// how much of a pool is in the backup: the sizes already measured for the app folders and extra folders that sit on it
function coveredOn(mount) {
  let t = 0;
  sizeItems.value.forEach((i) => {
    if (i.bytes == null || !(i.path === mount || i.path.startsWith(`${mount}/`))) return;
    if (i.key.startsWith('appdata:')) { if (!(s.sources.appdata_skip || []).includes(i.key.slice(8))) t += i.bytes; }
    else if (i.key.startsWith('extra:') && (s.sources.extra_paths || []).includes(i.path)) t += i.bytes;
  });
  return t;
}
function note(r) {
  const c = r.c;
  if (r.pool && c.state === 'contains') { const b = coveredOn(r.path); return b ? `About ${fmtBytes(b)} of it is backed up${r.bytes ? `; the rest (${fmtBytes(Math.max(r.bytes - b, 0))}) is not` : ''}.` : 'Some of it is backed up.'; }
  if (c.state === 'left-out') return `Left out${c.reason ? `: ${c.reason}` : ' (no reason written down)'}`;
  if (c.state === 'partly' || (c.state === 'managed' && c.partly)) return `In the backup, except ${c.below.map((e) => e.pattern).join(', ')}.`;
  if (c.state === 'managed') return 'In the backup.';
  if (c.state === 'managed-off') return 'Not in the backup.';
  if (c.state === 'contains') return 'Some of it is backed up.';
  if (c.state === 'none' && r.pool) return 'Nothing here is backed up.';
  return '';
}
const sizeText = (r) => {
  if (r.bytes != null) return fmtBytes(r.bytes);
  if (r.net) return 'not measured';
  return r.measuring ? 'measuring…' : '–';
};

let queue = Promise.resolve();
function measure(path) {
  const k = kids[path]; if (!k || k.measuring) return;
  k.measuring = true;
  queue = queue.then(async () => {
    try { await doAction(s, { type: 'measure_tree', path }, 'Measuring folder sizes', 300000); const r = await fetchTree(path); if (r && r.dirs) k.dirs = r.dirs; }
    catch (e) { k.error = `Could not measure ${path}.`; }
    k.measuring = false;
  });
}
async function load(path) {
  if (!kids[path]) kids[path] = { dirs: null, loading: false, error: '', measuring: false };
  const k = kids[path];           // read back through the reactive object, not the plain one just assigned
  k.loading = true; k.error = '';
  try {
    const r = await fetchTree(path);
    if (!r || r.error || !r.dirs) { k.error = (r && r.error) || `Could not list ${path}.`; k.dirs = []; } else k.dirs = r.dirs;
  } catch (e) { k.error = `Could not list ${path}.`; k.dirs = []; }
  k.loading = false;
  if ((k.dirs || []).some((d) => d.bytes == null && !d.net)) measure(path);
}
function toggle(path) { open[path] = !open[path]; if (open[path] && !(kids[path] && kids[path].dirs)) load(path); }
onMounted(() => { const first = (ctx.pools || []).find((p) => !/^(fuse|nfs|cifs|smb)/.test(p.fstype) && p.mount === (ctx.appdata || '').split('/').slice(0, 3).join('/')); if (first) { open[first.mount] = true; load(first.mount); } });
</script>

<style scoped>
.tree { border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity)); border-radius: 6px; overflow-wrap: anywhere; }
.tree-row { display: flex; align-items: flex-start; gap: 4px; min-height: 40px; padding: 4px 8px 4px 4px; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.tree-row:first-child { border-top: 0; }
.tree-chev { flex: 0 0 32px; width: 32px; height: 32px; display: inline-flex; align-items: center; justify-content: center; background: none; border: 0; cursor: pointer; color: inherit; }
.tree-state { flex: 0 0 40px; width: 40px; height: 40px; margin: -4px 0 -4px -4px; display: inline-flex; align-items: center; justify-content: center; background: none; border: 0; cursor: pointer; color: inherit; }
.tree-state:focus-visible, .tree-chev:focus-visible { outline: 2px solid currentColor; border-radius: 6px; }
.st-managed .tree-state, .st-managed-off .tree-state { cursor: help; }
.tree-main { flex: 1 1 auto; min-width: 0; padding-top: 5px; }
.path { white-space: normal; word-break: break-all; }
.tree-name { line-height: 1.3; }
.tree-note { color: rgba(var(--v-theme-on-surface), 0.75); }
span.tree-chev { cursor: default; }
.tree-size { flex: 0 0 auto; padding-top: 5px; font-variant-numeric: tabular-nums; white-space: nowrap; text-align: right; }
.tree-size.dim { opacity: 0.55; font-size: 0.85em; }
.struck { text-decoration: line-through; opacity: 0.8; }
.is-root { font-weight: 500; }
.tree-link { color: rgb(var(--v-theme-primary)); }
</style>
