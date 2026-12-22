# KeyboardStore

Use `StoredFile` for JSON a person would miss. It distinguishes unreadable files from missing ones and moves unreadable data aside before saving.

- The keyboard needs Full Access to write to `AppGroup.library` and can't write to the group's root. iOS can delete the group during an install. Keep local copies of settings and clipboard history. A missing shared value mustn't erase a local one.
- Keep one `MemoryStore` per controller. iOS reuses processes and different hosts can have live keyboards at once. Save only against the version that controller read successfully or last wrote.
- Keep clipboard history on its own queue. iOS can silently deny reads unless Paste from Other Apps is Allow. Fetch link icons by site name alone.
- Check docs/backup.md before changing storage. Keep `SessionLogs` out of iCloud, `Backup` and `scripts/backup`. Only explicit sharing should take a typing log off the device.

## Dictation

- The app owns status and holds a file lock while its mic is on. Trust the lock for `micIsOn` because the kernel releases it if the app dies. The keyboard writes `host` before signaling.
- Claim a note by removing its file. Type the answer only if its keyboard ID matches the appearance that sent `finish`. If the user stopped in the app, the note has no keyboard ID and the next keyboard can type it.
- For local capture, move the sound before publishing `Made`. In `App/Transcripts/Transcripts.swift`, take recordings before edits and defer edits for recordings still pending. Resume a draft only in its original field. Never track dictation edits in private fields.
