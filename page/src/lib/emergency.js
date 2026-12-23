// The short "do these first" list for when something has gone wrong. It is shown first on a phone, and can be
// downloaded as a text file to keep somewhere that is not on the NAS (the page cannot load if the NAS is down).
const place = (d) => `${d.name || d.id} (${d.type === 'folder' ? d.path : `${String(d.remote || '').replace(/:?$/, ':')}${d.dir || ''}`})`;
// Built from the saved backup locations, so the list names your own places.
export function emergency(destinations = []) {
  const on = destinations.filter((d) => d.enabled !== false);
  const where = on.map(place).join(' and ') || 'the places listed under Settings, Where backups are kept';
  const off = on.filter((d) => d.role === 'offsite').map(place).join(' and ');
  return [
    ['Do not wipe or reformat anything.', `Your backups are in: ${where}.`],
    ['One app is broken?', 'Restore, then Put an app back. It takes seconds when an undo point exists.'],
    ['A disk is missing?', 'A pool that keeps two copies carries on working. Get a disk at least as big, then follow the steps on a computer.'],
    ['The NAS will not start?', 'If you made a spare boot stick (MOS_BACKUP), restart and choose it in the boot menu.'],
    ['Everything is gone?', `You need your backup password (from your password manager) and your off-site copy${off ? `: ${off}` : ''}.`],
    ['A big recovery?', 'Use a computer: Restore, then Something broke badly.'],
  ];
}
export function emergencyText(destinations = [], nas = 'this NAS') {
  return [`If something has gone wrong with ${nas}, do these first`, '', ...emergency(destinations).map((e, i) => `${i + 1}. ${e[0]} ${e[1]}`), '', 'Keep this somewhere that is not on the NAS.', ''].join('\n');
}
