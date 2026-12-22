// Browser harness: the plugin page with Vuetify, light or dark (?theme=dark), and fake data. Not shipped.
import { createApp } from 'vue';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import 'vuetify/styles';
import Plugin from '../src/Plugin.vue';
import settings from '../tests/fixtures-sample/settings.json';
import sampleStatus from '../tests/fixtures-sample/status.json';
import { makeStatus, watch, makeUpd } from './mock.js';

const q = new URLSearchParams(location.search);
const dark = q.get('theme') === 'dark';
const status = { ...sampleStatus, ...makeStatus(), features: { ...sampleStatus.features, ...makeStatus().features }, alerts: {} };
status.media.watch = watch();
status.media.boot = { managed: true, ready: true, last: { at: new Date(Date.now() - 2 * 3.6e6).toISOString(), seconds: 14, state: 'ok' } };
const upd = makeUpd();
['sonarr', 'radarr', 'bazarr', 'lidarr', 'homeassistant', 'uptime-kuma'].forEach((n, i) => upd.containers.push({ ...upd.containers[i % 4], name: n, version: `${i + 1}.${i}`, status: i % 3 === 0 ? 'available' : 'current' }));
window.fetch = async (url, opts = {}) => {
  const body = opts.body ? JSON.parse(opts.body) : null; let out = {};
  if (String(url).endsWith('/plugins/query')) {
    const a = body.args[0];
    if (a === '--status') out = status; else if (a === '--settings') out = { ...settings, media: { enabled: true, mode: 'keep_both', dirs: ['movies', 'TV'] } }; else if (a === '--updates') out = upd;
    return { ok: true, json: async () => ({ success: true, output: out }) };
  }
  return { ok: true, json: async () => ({ status: 'started' }) };
};
const vuetify = createVuetify({ components, directives, theme: { defaultTheme: dark ? 'dark' : 'light', themes: q.get('primary') ? { dark: { colors: { primary: q.get('primary'), success: q.get('primary') } }, light: { colors: { primary: q.get('primary') } } } : undefined } });
createApp(Plugin).use(vuetify).mount('#app');
