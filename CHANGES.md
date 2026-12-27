# Changes

## 2026-12-27

- Manual backup copied the whole App Group Library to the Mac before deleting the typing log there. The device copy in `scripts/backup` now lists the group and skips SessionLogs and its consent and lock files before transfer. Keep ordinary group files in the backup. After upstream changes, check the copy boundary with `TypingLogBackupTests` so segments, exports and unfinished files never reach the Mac.
- A reset left readable words and taps in the extension file. Losing the reset preference could bring them back. `MemoryStore.swift` now clears the superseded file on the first refresh that sees the reset, using `MemoryFileRevision.swift` for replacement and removal if the disk cannot accept a replacement. Preserve intentional tokenless restores and unreadable files.
- A keyboard could overwrite a replacement memory file with an identical date. The version check in `MemoryStore.swift` now includes the file number so old readers cannot save over it. After upstream changes, keep both checks in the existing memory queue and run `MemoryStoreTests.swift` for resets, fresh learning and stale writers.
