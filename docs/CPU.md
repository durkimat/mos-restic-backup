# CPU power and heat

Setup, "CPU power and heat". For AMD machines using the `amd-pstate-epp` driver; other CPUs show "this computer does not let the plugin control the CPU speed".

MOS's own CPU setting only chooses the governor (powersave / performance). It cannot stop a single busy core from boosting to the top speed, which on a small machine in a cupboard means 85 °C and more. This panel adds:

| Setting | What it does |
|---|---|
| Boost: off | boost switched off; no core exceeds the normal speed (3.8 GHz on a Ryzen 7 PRO 8845HS) |
| Boost: limited | boost on, every core capped at the chosen speed (default 4200 MHz). A lone busy core can still go above the base speed, but never into the range where voltage and heat climb steeply |
| Boost: full | no limit (the CPU's own maximum) |
| Energy preference | `power`, `balance_power` (default), `balance_performance`, `performance`, or "leave as it is". Turns off the kernel's dynamic EPP first, which otherwise pins every core to `performance` and refuses writes ("Device or resource busy") |

The cap is the same for every core. Linux can cap cores one by one, but a lone job moves between cores every few seconds, so any core left free to boost soon gets the job and the chip runs hot again (tested: 80-86 C with the two best cores left free, against 56 C with every core capped at 4.2 GHz).

Measured on an 8845HS with one ffmpeg thread at 100%: boost full 87 °C at 4.9 GHz, limited to 4.5 GHz 62 °C, limited to 4.2 GHz 56 °C, boost off 54 °C at 3.8 GHz.

It is applied when you press Save and apply, and again at every start by a `@reboot` job ("MOS Restic Backup: cpu"). The governor is never touched. The fans are run by the machine's firmware and cannot be changed from here.

Engine: `engine/mrb-cpu.sh status|apply`. Tests: `tests/cpu.test.sh` (pretend /sys tree) and `page/tests/cpu-panel.spec.js`.
