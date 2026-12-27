# Changes

## 2026-12-27

- An oversized header could discard a valid cut marker. `SessionLogs.swift` now uses the existing size-limit handler so dropping rankings can save a bounded marker. After upstream changes, run `SessionLogsTests` for both recoverable headers and oversized empty stops.
- The manual backup filter missed the dotted lock names. `scripts/backup` now skips both before device copy. After upstream changes, keep the consent and locks off the Mac while copying ordinary Library entries, covered by `TypingLogBackupTests`.
- Manual backup copied the whole App Group Library to the Mac before deleting the typing log there. The device copy in `scripts/backup` now lists the group and skips SessionLogs and its consent and lock files before transfer. Keep ordinary group files in the backup. After upstream changes, check the copy boundary with `TypingLogBackupTests` so segments, exports and unfinished files never reach the Mac.
- A reset left readable words and taps in the extension file. Losing the reset preference could bring them back. `MemoryStore.swift` now clears the superseded file on the first refresh that sees the reset, using `MemoryFileRevision.swift` for replacement and removal if the disk cannot accept a replacement. Preserve intentional tokenless restores and unreadable files.
- A keyboard could overwrite a replacement memory file with an identical date. The version check in `MemoryStore.swift` now includes the file number so old readers cannot save over it. After upstream changes, keep both checks in the existing memory queue and run `MemoryStoreTests.swift` for resets, fresh learning and stale writers.
- When the clock moved back, eviction could discard every new checkpoint. `SessionLogs.swift` now protects the file just published while trimming older files to 64 MiB. Preserve saved dates and segment order.
- A stopped segment with no steps could bypass the 4 MiB limit through its header. `SessionLogs.swift` checks the header and closing bytes before visiting steps. After upstream changes, run `SessionLogsTests.swift` for oversized headers, whole-step cuts and clock rollback. Keep valid memory-stop markers shareable.
