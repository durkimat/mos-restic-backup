import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import CpuPanel from '../src/panels/CpuPanel.vue';

const cpu = JSON.parse(readFileSync('tests/fixtures-sample/cpu.json', 'utf8'));
let live;
beforeEach(() => {
  live = { ...cpu };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  global.fetch = vi.fn(async () => ({ ok: true, json: async () => ({ success: true, output: live }) }));
});
afterEach(() => { document.body.innerHTML = ''; });
const vuetify = createVuetify({ components, directives });
const q = (sel) => document.querySelector(sel);
const mountIt = (cfg) => { const settings = { cpu: { enabled: false, boost: 'limited', max_mhz: 4200, energy: 'balance_power', ...cfg } }; const w = mount(CpuPanel, { props: { settings }, global: { plugins: [vuetify] }, attachTo: document.body }); return { w, settings }; };

describe('CPU power and heat panel', () => {
  it('shows what the CPU is doing now in plain words', async () => {
    mountIt(); await flushPromises();
    const t = q('[data-test=cpu-live]').textContent.replace(/\s+/g, ' ');
    expect(t).toContain('54 °C'); expect(t).toContain('3.8 GHz'); expect(t).toContain('boost off');
  });
  it('hides the choices until the switch is on', async () => {
    mountIt(); await flushPromises();
    expect(q('[data-test=boost-limited]')).toBeNull();
  });
  it('offers off, limited and full boost with a speed limit for limited', async () => {
    mountIt({ enabled: true }); await flushPromises();
    expect(q('[data-test=boost-off]')).toBeTruthy(); expect(q('[data-test=boost-limited]')).toBeTruthy(); expect(q('[data-test=boost-on]')).toBeTruthy();
    expect(q('[data-test=cpu-cap]')).toBeTruthy();
    expect(q('.v-messages').textContent).toContain('5.1 GHz');
  });
  it('has no speed limit field when boost is off or full', async () => {
    mountIt({ enabled: true, boost: 'off' }); await flushPromises();
    expect(q('[data-test=cpu-cap]')).toBeNull();
  });
  it('changing the choice edits the settings and nothing else', async () => {
    const { settings } = mountIt({ enabled: true }); await flushPromises();
    q('[data-test=boost-off] input').click(); await flushPromises();
    expect(settings.cpu.boost).toBe('off'); expect(settings.cpu.max_mhz).toBe(4200); expect(settings.cpu.energy).toBe('balance_power');
  });
  it('says so when the computer cannot do this', async () => {
    live = { supported: false, reason: 'this CPU has no frequency control here' };
    mountIt({ enabled: true }); await flushPromises();
    expect(q('[data-test=cpu-unsupported]').textContent).toContain('no frequency control');
  });
  it('Refresh reads the CPU again', async () => {
    mountIt(); await flushPromises();
    live = { ...cpu, temperature_c: 61 }; q('[data-test=cpu-refresh]').click(); await flushPromises();
    expect(q('[data-test=cpu-live]').textContent).toContain('61 °C');
  });
});
