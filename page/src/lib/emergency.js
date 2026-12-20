// The short "do these first" list for when something has gone wrong. It is shown first on a phone, and can be
// downloaded as a text file to keep somewhere that is not on the NAS (the page cannot load if the NAS is down).
export const EMERGENCY = [
  ['Do not wipe or reformat anything.', 'Your backups are on the second disk pair (HDD_raid1) and in OneDrive.'],
  ['One app is broken?', 'Restore, then Put an app back. It takes seconds when an undo point exists.'],
  ['A disk is missing?', 'The NAS keeps working on the other disk of the pair. Get a disk at least as big, then follow the steps on a computer.'],
  ['The NAS will not start?', 'Restart it and choose the spare stick (MOS_BACKUP) in the boot menu.'],
  ['Everything is gone?', 'You need your backup password (from your password manager) and the guide kept in OneDrive, in MOS-NAS-Backups.'],
  ['A big recovery?', 'Use a computer: Restore, then If the worst happens.'],
];
export function emergencyText(nas = 'this NAS') {
  return [`If something has gone wrong with ${nas}, do these first`, '', ...EMERGENCY.map((e, i) => `${i + 1}. ${e[0]} ${e[1]}`), '', 'Keep this somewhere that is not on the NAS.', ''].join('\n');
}
