# Changes

## 2026-12-27

- Manual backup copied the whole App Group Library to the Mac before deleting the typing log there. The device copy in `scripts/backup` now lists the group and skips SessionLogs and its consent and lock files before transfer. Keep ordinary group files in the backup. After upstream changes, check the copy boundary with `TypingLogBackupTests` so segments, exports and unfinished files never reach the Mac.
