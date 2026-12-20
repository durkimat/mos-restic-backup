// The shape of each status badge carries its meaning, so it still reads without colour.
export const BADGE = {
  ok: { icon: 'mdi-check', color: 'success', text: 'Working' },
  run: { icon: 'mdi-sync', color: 'primary', text: 'Running now' },
  wait: { icon: 'mdi-clock-outline', color: undefined, text: 'Waiting for its first run' },
  you: { icon: 'mdi-account-check-outline', color: undefined, text: 'You choose when' },
  note: { icon: 'mdi-information-variant', color: 'info', text: 'Note' },
  warn: { icon: 'mdi-exclamation-thick', color: 'warning', text: 'Needs attention' },
  bad: { icon: 'mdi-alert-octagon', color: 'error', text: 'Problem' },
};
export const MARK = { seal: 'mdi-check-decagram', half: 'mdi-progress-check', dashed: 'mdi-decagram-outline', fail: 'mdi-alert' };
