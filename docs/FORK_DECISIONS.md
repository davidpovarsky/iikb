# Fork decisions

Where Niv, the Hebrew line of this fork, deliberately differs from upstream iikb, and why. Read this before changing or
reverting one of them, and before the next upstream merge. "Reason not recorded" means the behavior was kept as it was
found and nobody wrote down why.

## Fixes gathered from every recent branch: what was rejected (2026-12-23)

The fixes that went in carry their reasons in the code and commits. These alternatives were looked at and left out:

- **A new dictation handoff (`c9026baf`, `4ab3d51f`, only on the Mac)** keeps only what a dictation had become
  when the keyboard closed. It no longer follows the dictation when the keyboard comes back to the same field, which
  upstream does on purpose, and it conflicts with upstream's rewritten voice extension. Open for the owner.
- **Reporting the public part of a dictation when its field turns private (`169dc807`).** Upstream drops it instead, and
  its test `PrivateFieldTests.becomingPrivateDropsLiveAndResumedDrafts` says so.
- **KenLM's own probability for cold next words (`6fa4f620`).** It gained one hit in 70, and its notes leave held-out
  acceptance open.

## Two Hebrew fixes on top of that merge (2026-12-22)

`fix/niv-formatted-offer-recovery` (`8db5d77d`) and then `fix/niv-mode-switch-1220` (`45cae3d3`) were merged at the
owner's request. The reasons below are from their commits and code.

- **A formatted paste offer is shown before its representations are loaded, and touching it asks again if none came.**
  It used to wait for all of them, and an empty answer hid it for good. Images and files still wait. An answer to an
  older request is dropped. Guards: `KeyboardControllerTests.formattedOfferIsVisibleBeforeDragPreparationCompletes`,
  `KeyboardControllerTests.emptyPasteProvidersAllowOneNewRequestAndRejectStaleCompletions`.
- **Only RTF, RTFD, HTML and web archives count as formatted.** Plain text that carries metadata of an unknown type is
  offered as text and pastes with a tap. Before, any unknown type sent it to the system's Paste menu. Guard:
  `ClipboardStoreTests.plainTextWithMetadataOffersTheTextWithoutChangingBoard`.
- **Switching between the Hebrew modes drops the old mode's suggestions at once, in the engine and in the bar.** Both
  are needed: upstream leaves a stale bar on screen until the next ranking is done, and refuses taps on it meanwhile.
  The bar is turned off and on again because only turning it off cancels a held suggestion, while the paste offer needs
  it on. Guards: `HebrewDomainTests.deferredModeSwitchDropsOldOffersAndKeepsHistory` (engine),
  `KeyboardControllerTests.switchingTheHebrewModeEmptiesTheBarAndKeepsTheFormattedOffer` (bar).

## Merge of upstream `4c1e41cf` into the Hebrew line (2026-12-22)

Upstream's structure (extensions that run in the keyboard, one document panel at a time, speech models as values, the
following word deciding an apostrophe) was taken as the base, and Niv's behavior put back on it.

### Typing

- **A bar ranked off the main thread is taken only by the corrector state it was copied from.** `Corrector.adopt` checks
  the source, the Hebrew style and the generation at the time of the copy, not the copy's generation when it finishes:
  ranking the word after an elision ("l'") follows the context again on the copy and gives it a new generation, so
  comparing that one refused every such bar and left it stale. Its rankings are kept only when the generation is still
  the same. Guard: `ForkMergeTests.aBarRankedApartAfterAnElisionIsTakenWithTwoLanguages`.
- **Undo takes a word out of the Hebrew style it was typed in.** Modern and sacred Hebrew keep separate histories, and
  each counted word remembers its own. Without it, undoing after a style switch removes a count from the wrong history.
  Guard: `ForkMergeTests.undoingAWordAfterAStyleSwitchTakesItOutOfTheStyleItWasTypedIn`.
- **Upstream's apostrophes from the following word ("were" to "we're") replace the fork's older rule, except where the
  languages that have the contraction are clearly not the ones being written.** Otherwise German's "hell" becomes
  "he'll" in a German sentence when English is on too. Guard: `ForkMergeTests.anEnglishContractionIsNotWrittenIntoGerman`.
- **The iPad's microphone key follows the Voice extension as well as its own switch**, as the iPhone's does, since the
  key opens that extension.

### Dictation

- **Every language but English is written by Apple's recognizer, whichever model is picked.** Niv offers Parakeet for
  English only and routes Hebrew to Apple. Upstream's new Whisper Small follows the same rule until someone measures its
  Hebrew. `SpeechModel.writes` is the one place that decides. Guard: `LocalDictationTests`.
- **The keyboard's loaded model follows the picked one, not the language of one dictation.** A Hebrew dictation through
  Apple would otherwise unload Parakeet, which then loads again for the next English one.
- **Apple's recognizer is asked for the dictation's own locale.** Upstream only ever asks for English.

### Keyboard

- **A field is private until its traits have been read.** The media shelf, the clipboard and the cloud prediction must
  not act on a password field in the moment before UIKit reports it.
- **Photos and Files keep their buttons beside the suggestions when the bar is too narrow for other actions**, the
  iPad's floating keyboard included. Upstream drops every action there. The fork's media settings promise that they stay
  visible. A panel over the document still hides them. Guard: `CustomKeysTests`.
- **A copied item is offered at once in a new field.** Upstream empties the bar on leaving a field and shows it again when
  the next words are ranked, which hid Niv's paste offer until the Hebrew models had answered. Guard:
  `KeyboardControllerTests.explicitlyCopiedMediaStaysDraggableWithoutCapturingTransientClipboard`.
- **Clipboard clips, transcripts, snippets and chats can be dragged into the app** on the panels upstream now owns; each
  asks its surface `allowsContentDrag`, so a private field or a missing Full Access still stops it.
- **The menu's order includes Photos and Files**, which upstream does not have.
- **Hebrew keys draw in the system font, SF Hebrew, at Apple's own sizes: 22 upright, 20 on a sideways iPhone, 27 on a
  sideways iPad.** The earlier 25 on the iPad (31 sideways), matched to photos, is ruled out: SF Compact has no Hebrew, so
  those letters drew in Arial Hebrew, enlarged until they were as tall as Apple's but never the same shape. Raycast's
  themes still take their share of the size. Guards: `HebrewAppleTypeTests`, `HebrewPadGlyphMetricsTests`.

### App

- **Rows that open another page use `chevron.forward`**, which turns around in Hebrew. `chevron.right` does not.
- **Visible text says Niv where the fork already said so.** The upstream name stays in text the fork has not changed.
- **Upstream's new texts have Hebrew strings** in the two `he.lproj/Localizable.strings` files.

## Ordinary text with markup around it pastes with a tap (2026-12-23)

At the owner's request. This narrows the 2026-12-22 rule on what counts as formatted: HTML, RTF, RTFD and web archives now
count only when they hold formatting (`ClipboardMarkup`), since browsers put HTML around every word they copy. A list of
one item and a table of one cell are plain, because that is how a browser copies a few words from inside one.

Rejected:

- Deciding by the types alone: plain and bold text from Safari have the same ones.
- UIKit's HTML reader: it needs WebKit and the main thread. Markup over 512 KB or unreadable stays formatted instead.
- Typing the plain text on a tap on any formatted offer: it would drop formatting silently, which
  `richClipboardOffersPreserveAllRepresentationsInsteadOfPastingFallbackText` forbids. Only the owner should change that.

## A tap on formatted text types its words (2026-12-23)

At the owner's request, after text copied from a chat with one bold phrase could not be pasted with a tap. This replaces
the last rejected point of "Ordinary text with markup around it pastes with a tap". A keyboard can only type text, so the
tap leaves the formatting out, and the offer says so; dragging it, or the app's own Paste, still keeps every
representation. Copied images, files and several items at once are unchanged. Guards:
`KeyboardControllerTests.aRichOfferTypesItsTextWithATapAndDragsEveryRepresentation`, `aTapBeforeTheMarkupIsReadPastesOnce`.

Rejected: refusing the tap with a notice, as since 2026-12-12. It left much ordinary copied text with nothing to tap.

## Hebrew touch correction on Space (2026-12-26)

Modern missed touch edits and splits. Mixed guessed at unfamiliar names. On Space, both modes check one
ambiguous tap against the active lexicon. A listed spelling can change only on a poorly aimed key, with a large
frequency lead and an attested continuation. Centered listed words stay whole. Explicit replacements still win.
Keep sacred mode and private fields on their previous paths. The bar uses the Space decision for its correction
label. A manual suggestion alone cannot authorize an edit. Avoid a cold vocabulary scan on Space.

**2026-12-27 — Centered slips.** A centered tap or one previous observation used to veto an unlisted typo.
Unlisted words can also recover one clear neighbor, swap, omission or extra letter. Short words and deletions
need stronger evidence. Two observations still protect a spelling. Reject unrestricted nearest-word search
because it rewrites names. Guards include `oneClearEditCanRecoverCenteredKeys` and
`oneObservationDoesNotTeachASlipButUndoDoes` in `HebrewTouchCorrectionTests`.

**2026-12-27 — Review.** A rare listed word could split, a repeated key could lose a prefix and a common
stem could displace an inflected form. Keep recognized prefix chains together on splits. Check edge deletions
on both local and general repairs. Protect prefix and future markers. Treat a final form before the stray letter or a repeated
key outside common possessive endings as evidence for a deletion. Quoted Hebrew gets only the unique local
repeat or final-form repair. Number-led Hebrew requires a whole listed measurement or time unit.

A pair of common words could be an unfamiliar name. Require the internal continuation, except for two very
frequent parts (each at least one per thousand) with a 10,000-fold lead after the space penalty. Repeated
boundaries need the link and triples need both links. A strong but unsupported compound stays intact so that
a second repair cannot delete a letter instead. This costs real splits and cannot identify every unknown name.
Match contacts without vowel marks or quote characters for protection. A dictionary contact
gets no extra rank. Index prefixes and quote readings in memory and bound personal and contact proposals
to 48 per source lookup. Persist the original spellings and counts only.

Automatic edits used to teach their own continuations and guessed tap labels. Keep word counts, learn
continuations from typed or picked words and keep deliberate spelling picks. Preserve old saved observations,
whose origins are unknown. Recompute the preceding words after restoring a split. With Predictive Text off,
Delete can offer just the Hebrew revert. Undo still removes the ordinary history step. Guards include
`inflectionsAndRepeatedPrefixesSurviveContext`, `compoundsNeedSupportAndTriplesNeedBothLinks`,
`automaticResultsDoNotTeachContinuations`, `onlySpaceDecisionsAreLabeledCorrections`,
`deleteOffersOnlyRevertWithPredictionsOff` and `prefixSourcesAreBoundedAndStayCurrent`.

**2026-12-27 — Picks and memory.** Keeping every Hebrew completion made ordinary picks permanent and
rebuilt the whole personal index. Count a pick normally. Add an undoable keep only for a first spelling
that Space could repair in context or that has an eligible touch neighbor. Update just that spelling on
choice, Undo and Redo. Literal keeps and reverts remain explicit. Ordinary short continuation rows used to
be copied across histories at load time. Read them directly and index only quote variants and wide rows.
Preserve saved spellings, totals, ranking ties and the 48-proposal bound. Tests include
`commonCompletionIsOnlyAnObservation`, `deliberateCandidateProtectsSpellingUntilUndo` and
`plainContinuationsUseOnlyTheSavedRow`.

**2026-12-27 — Recovering slips.** A plausible attached prefix vetoed every repair when the word also
looked splittable. Veto the split and any change to that prefix. Allow a clear same-length repair to a
common spelling with the prefix intact. Keep the full veto for an unsupported compound. A trailing key
beside the preceding one in the same row can also be an extra key after four letters if it is outside
the protected Hebrew endings. Preserve automatic learning exclusions. Restoring guessed labels increased
letter errors in the development replay. Guard these boundaries in
`anAttachedPrefixVetoesTheSplitButAllowsAStemSlip`.

On unseen text this removed 71 final word errors in 100,032 simulated words. It added three wrong edits, all on
words already mistyped, and changed no further correct word. Mixed still leaves more slips than the decoder before
2026-12-26 when typing is very imprecise (noise 0.25). That decoder made about eight times as many wrong edits and
changed correct words, so do not bring it back to close the gap.
Rejected after one trial each: replacing a rare listed word beside a far more frequent one (new wrong edits, also
on centered taps), a separate final-letter repair after a prefix (no measured gain), and restoring a listed product
from one neighboring key (new wrong edits and changed names).

## The opening: the keys of the icon land, once (2026-12-25)

- **What:** On the first full launch the icon's keys land row by row, the space bar closes them, and the name is typed.
  One second. Only once, because the app is opened for its settings; the keyboard extension has none. A tap skips it.
  With Reduce Motion the finished picture only fades in.
- **Why:** Owner request: an opening that suits each app, as in Nook (2026-12-25).
- **Not played:** again after the first full launch, or when a link, a document, a notification or a shortcut opened the
  app (the next full launch still has it); when tests launch the app with arguments, unless `-AppOpening` is one of
  them. Whoever already has the app sees it once, after the update.
- **Why this way:** a window of its own leaves the app's screens untouched, and Core Animation keeps moving while the
  app's own preparation holds the main thread, where a SwiftUI animation would stand still. The movement starts at
  `willEnterForeground`, because some apps begin that work before `didActivate`.
- **If undone:** nothing else changes; the launch screen is as it was.
- **Where:** `App/AppOpening.swift` (the same code in every iTorah app), `App/AppOpeningArt+Niv.swift`, one line in
  `AppDelegate`.

## An iPad's gap over the keys picks the suggestion, and a flick needs half a key (2026-12-26)

- **What was:** on an iPad the gap between the bar and the keys typed a letter of the top row, even right under a
  suggestion, and a drag of 0.35 of a key's height typed the key's second character.
- **What changed:** iPads only. While a suggestion shows, a tap from the bar down to the top of the keys picks it; without
  one the gap still types. A flick now takes half a key's height.
- **Why:** the owner's typing (build 33) put a stray letter where a shown correction was reached for, and digits inside
  words. Those stray taps ended far above every other tap on the top row, so no real key tap is given up.
- **Do not undo:** iPhones keep `docs/design.md`'s reach for the top row. A key itself always types. A longer drag than
  0.8 of a key's width is still a swipe where slide to type is on, so a flick's distance must stay below it.
- **Guards:** `KeyboardViewTouchTests.theGapOverAPadsKeysIsTheSuggestionsAndTheKeysWithoutOne`,
  `aFastTapThatDragsDownAPadKeyStillTypesItsLetter`, `aFlickDownOnAPadKeyTypesItsSecondary`, `aPhonesTopRowKeepsItsReach`.
- **Not measured:** the typing log keeps where a finger lifts, not where it came down, so the half is a judgement.

## Typing log timing and offline analysis (2026-12-27)

- The shared log could replay edits, but it could not distinguish a late touch from work on the main thread or a
  ranking that arrived after the next key. FullKeyboard now supplies a monotonic clock and session metadata.
  KeyboardUI associates timings with existing engine events, including a finger released after rollover.
- Ranking samples live outside the replay inputs so a discarded result cannot refresh the bar during replay.
  A changed cloud bar records only the resulting suggestions and their source. Rejected recording the request or
  credentials, and using a diagnostic file to enable timing independently of typing-log consent.
- Per-step correction and undo counts distinguish engine decisions from inferred edits. The Hebrew
  `scripts/typing-report` reconstructs words from edits, flags inferences and missing measurements, and redacts
  words matching private collections. It never needs to contact a service or run the correction engine.
- Keep older logs replayable without timing data. Preserve private-field shutdown, opt-in, generation checks,
  deletion, background writes, exclusion from backups and explicit sharing. Timing must never decide what is typed.
- The first report hid matches from every private collection, including learned memory. That hid ordinary
  session words. The report now shows only session edits, visible offers and picks, masking matches from
  contacts, snippets and text replacements even beside quotes or during immediate expansion. Never enumerate
  those collections or memory. Use `--words` for the full list and `--hide-text` to suppress text in either
  format while keeping steps, positions and measurements.
- Summing edits lost multiword reversions and could join a snippet to its trigger. Apply edits in order,
  including undo and redo, and keep late host echoes separate from field changes. Treat missed bar taps,
  possible downward flicks and offered splits as inferences. Never claim a measurement absent from the log.
- A ranking request keeps its originating step and log identity even if the clock is reused. A cloud reply
  replaces a fresh local bar during offline replay. A source label alone cannot replace a pending local
  ranking. Preserve checks on edits and local results, independent of timings.

## One typing log to share (2026-12-27)

- A short keyboard load used to write learned memory in full at each corrector change. Sharing meant choosing a
  single load. Whole-file or whole-memory hashes miss small changes, and a chain of files would lose its base
  on eviction. Keep a self-contained checkpoint per controller, named with a UUID so simultaneous loads cannot
  overwrite one another. A later save from the same controller replaces its checkpoint by rename under the
  existing lock. Publish before trimming to 64 MiB, oldest first. Ignore an interrupted staging write.
- Each checkpoint is a single JSON session. The first step with words has the original `words.memory`.
  Later snapshots use `words.memoryDelta` relative to the preceding snapshot. Recursively merge objects,
  delete keys whose value is null, and replace scalars and arrays. An empty object leaves a snapshot unchanged.
  Memory has no literal null values. Dictionary order and the order of the kept-word set have no meaning.
  The keyboard compares the typed fields supplied by memory's Codable implementation before encoding.
  Do not serialize and parse a second full memory in the extension.
- The app streams `{"version":1,"sessions":[...]}` oldest first. The same delta rule carries across session
  boundaries in that file only. A session without snapshots leaves the base alone. Old full snapshots are
  differenced on export, without rewriting the originals. The file date (`savedAt`) is the start for new
  checkpoints and the existing modification date for legacy files. Archive size counts the retained JSON files.
- Build the temporary export inside the backup-excluded SessionLogs folder. Open it under the consent lock,
  merge outside the lock, then check the generation under lock before publishing. Deletion, revocation, eviction
  and the next export remove temporary files. Never recreate the folder from an outstanding export. Preserve
  opt-in, private-field shutdown, explicit sharing, background writes and the backup exclusions.
- `scripts/replay --session 2 log.json` expands memory up to session two and replays only that session.
  Session numbers start at one, steps at zero. The default is session one. Timing never drives replay.
  `scripts/typing-report a.json b.json` numbers sessions in argument and file order, resets field state between
  them and aggregates measurements. Select `--session 2` or inclusive UTC dates with `--from YYYY-MM-DD`
  and/or `--to YYYY-MM-DD`. Use startedAt, then savedAt, excluding undated sessions only for date filters.
  Never print learned memory or use it as a word source.

### Deleted touches and unreadable sessions (2026-12-27)

- Looking only at surviving words discarded mistakes that the typist immediately erased. Keep the originating
  step for each finding and mark it deleted when a later edit removes that character. Inspect the affected word
  before removing text. Remember split offers even if replaced before the next key. Match joined spelling with
  Hebrew final forms folded, allowing one inserted or substituted medial final letter. Keep these inferences separate from the
  list of surviving words. A replacement of whitespace or punctuation alone is not a word correction.
- In KeyboardView's type event, `_0.action.character._0` is the pressed key. `_1.key` is the selected character
  that TypingEngine uses. A Hebrew key selecting its digit or symbol secondary records the flick. Only the
  suspicion that it was accidental is inferred from adjacent letters or later deletion. For sparse old events
  use the Hebrew iPad secondary mapping. Reject the reverse direction and ordinary number-page digits.
- Use the physical first row from the logged grid. A tap with suggestions visible at or above the first eighth
  of that row is a possible missed suggestion. Report the logged y coordinate in points. A medial final letter
  is weaker evidence. A lone letter without geometry is insufficient. Preserve masking and `--hide-text`
  for every finding, including deleted words. Never substitute the standard decoding grid for touch geometry.
- Previously one unreadable checkpoint prevented all sharing. The version 1 envelope now also carries
  `"skipped": N`, a count only. Report the sum across input archives, even when filtering the included sessions.
  Skip unreadable inputs without advancing the memory base or including them in the filename dates. Keep the
  originals on disk. Fail if no session is readable or writing fails. Preserve the publication lock, generation
  check and removal of temporary files on deletion or revocation.

### Deletion, bounded checkpoints and replay after review (2026-12-27)

- An atomic consent replacement needed free space before deletion could release any. Under the consent lock,
  truncate the consent file first. An empty file means a purge in progress. Never infer consent from defaults
  in that state. On interruption, finish removing sessions and shares on the next status check and stay off.
  A successful uninterrupted manual delete can resume with a fresh generation. A failed cleanup blocks recording.
- Encoding used to hold up every keyboard checking consent. Encode the header and compact steps separately
  before locking. Serialize staging writers separately, open the backup-excluded checkpoint under the consent
  lock, write outside it, then recheck the generation under that lock before atomic rename and oldest-first
  eviction. A killed writer can leave an unpublished staging file. Never publish a partial write.
- A step count alone let long field reads and repeated snapshots fill the extension. Allow an estimated
  1 MiB for events including text and timings, and 3 MiB for retained learned-memory snapshots. This allows
  two roughly 1.27 MB snapshots while limiting both the work at close and retained copies during typing.
  Stop before the first step over either budget. Reject encoded checkpoints over 4 MiB without replacing
  the last good file. The 64 MiB store limit still applies. Replay of older files bypasses the recording budget.
- Export from the initial list of files, opening each complete checkpoint independently. Concurrent saves
  can give an earlier version of A and a later version of B. Neither session depends on the other on disk.
  Split the mapped steps array between whole steps in batches of about 256 KiB, including for large older
  files. On bad input roll back both that session's output and its memory base. Keep the date range in the
  visible name, give every export its own UUID directory and remove it on failure or cancellation, including
  cancellation immediately after publication. A previously shared URL must never refer to a later export.
- Swift compares canonically equivalent keys as equal. A JSON object cannot reliably express both spellings
  as separate delete and insert operations in Swift. Compare UTF-8 recursively. On a spelling collision emit
  a fresh `memory` base instead of `memoryDelta`. Replace `kept` when its spellings change. Readers must reset
  at every full snapshot, including within a session. The report discards both fields without reading words.
- The report lost the snippet-prefix key and could print an expansion joined to more typing. Track the
  prefix and mask the continuation through the next space, including touches, picks and the optional word
  list. Match private text in composed words and split offers too. Keep subsequent independent words usable.
- Replay used to treat a second file as a fixture name. Only accept a bare case name without an extension
  or path, and reject existing paths. Match the bundled mixed Hebrew lexicon and network as well as modern
  Hebrew. Record the optional `words.lexicon.corpus` flag for Hebrew. With no flag, retain the existing
  modern Hebrew assumption and use the mixed corpus for deferred suggestions as in FullKeyboard. A plain
  mixed lexicon can offer different words. Reject unknown model sizes and never use timing to drive replay.

### Keep recording when learned memory grows (2026-12-27)

- The 3 MiB snapshot estimate could stop a whole session at the next corrector change. Typing and timing
  take priority. Keep the event and snapshot budgets separate. Count small integer frequencies as one digit.
  Retain snapshots with Swift copy-on-write storage while they fit. Beyond that budget keep the event, timing,
  model, grid, contact and replacement metadata, and record the zero-based index in `omittedMemorySteps`.
- For an omitted snapshot, reuse the preceding memory in this session (an empty delta), or start with empty
  learned memory if there is no local base. Never borrow the previous session's memory for the first omission.
  This keeps old JSON readers usable. Replay and the report warn from the first omission. Treat later replay
  differences with caution. The report lists every omission and continues masking private text.
- If actual encoding exceeds 4 MiB, retry without learned memory before cutting events. Keep a whole-step
  prefix and discard references to later steps. The optional `cut` is `eventBudget` at the 1 MiB event estimate
  or `encodedBytes` at the final file ceiling. The first unrecorded index is the saved step count. Never replace
  a good checkpoint with a prefix that contains no edits. Older files without these fields remain readable.
- The absence of an ignored tap does not identify the recording build. Report that no reasons were recorded
  instead of declaring a missing measurement. Keep the report and replay helpers usable on Python 3.9,
  including UTC dates ending in Z.

### Consent damage, interrupted deletion and save peaks (2026-12-27)

- An empty consent file used to request deletion. Only a decoded `purging` record may authorize cleanup
  after an interruption. Empty, damaged and unreadable records mean off. Keep the sessions, ignore old opt-in
  values and allow explicit re-enabling with a fresh generation. A legacy off preference alone cannot erase data.
- Clear both legacy preferences before revoking consent under the shared lock. Replace read-only consent
  through its directory. If a new file cannot be allocated, overwrite the existing record or unlink it.
  Without a consent file, deletion can free space first. Lock the library during first lock creation so that
  even a volume with no free inodes can be cleared. Report a failed revocation to Settings. Single-session
  deletion must rotate an active generation and throw on failure. Only a completed manual deletion may
  resume an enabled log. Keyboard startup only observes a pending purge. The app finishes it with logging off.
- Stage each checkpoint under a fresh UUID. Reclaim abandoned stages, including the old shared `.pending`,
  under the writer and consent locks. Never publish another writer's bytes. Recheck generation at rename.
- Give each excluded-from-backup export directory a process UUID and a share UUID. The app reclaims earlier
  launches' temporary and completed exports on settings load, archive inspection and before export. Preserve
  open sheets in this launch until `SessionLogs.finishSharing(_:)` or explicit deletion. The keyboard must
  never sweep shares. Use the ordinary JSON decoder for unrecognized layouts such as escaped step keys
  within the 4 MiB checkpoint limit. Keep the batched path for large legacy files.
- Several MiB of learned memory could fit the cumulative budget but need much more scratch space to encode.
  Limit one snapshot to an estimated 1,350,000 bytes, enough for the 1.3 MB reference workload. Keep the
  3 MiB cumulative budget and the existing omission indices, event timing and replay warnings. Never stop
  recording typing just because a snapshot exceeds either budget.

## The typing log has one share button (2026-12-27)

- **What:** Settings › Privacy & Data lists no files any more. One row, with the dates it covers, shares every kept
  session as one file, made when it is tapped. The text beside the switch names the times, the device model, the iOS
  version and the layout the log now holds.
- **Why:** Owner request. iOS loads the keyboard again and again, and each load was a row and a file of its own.
- **Why this way:** the file is prepared before the share sheet opens, with a spinner and an alert if it fails. A
  `ShareLink` that makes its file lazily shows neither. The temporary file is removed once the sheet closes; the kept
  sessions stay until the log is deleted or turned off. `SessionLogs.finishSharing` removes it, because the file sits
  in a folder of its own that has to go too. The log is read before its status, so that a deletion a crash cut short
  is finished first and the row does not go on offering to try again.
- **Must not break:** off by default, deletion, and nothing leaves the device without the share sheet.
- **Where:** `App/Settings/TypingLogBox.swift`, `RecordingShare.present`.

## Turning the typing log on repairs an unreadable consent file (2026-12-27)

- **What was:** with a consent file nobody may read, turning the log on reported success and the log stayed off. An
  atomic write keeps the permissions of the file it replaces. The kept sessions were not lost, only hidden.
- **What changed:** every write of the consent file sets its permissions to owner read and write. The shared file and
  the kept sessions are now named "Niv typing …" instead of "iikb typing …"; the sender sees that name.
- **Must not break:** an unreadable or damaged consent still means off, with nothing erased. Turning off still deletes
  everything, also on a full disk: the permissions are set after the write and their failure stops nothing.
- **Guarded by:** `SessionLogsTests.corruptConsentStopsRecordingWithoutErasingAnything` (needs a Mac simulator; as root
  in a Linux container the unreadable case cannot fail). `scripts/typing-report` does not read the file's name.

## The only suggestion takes the empty room beside it (2026-12-27)

- **What was:** with word suggestions off and autocorrection on, a delete right after a correction offers the original
  word alone. A long one was cut to one slot on an iPhone ("אנירוצה" lost its last letter) beside two empty slots.
- **What changed:** when nothing else is in the bar, the suggestion's slot grows to its text, over the empty slots at
  most. A short word, or one with a word or an emoji beside it, keeps its slot and `docs/design.md`'s fade.
- **Must not break:** the suggestion starts where it did, and a tap anywhere on the visible word picks it.
- **Where:** `SuggestionBar.loneWidth`. **Guard:** `ModeToolbarTests.aLoneLongSuggestionTakesTheEmptyRoomBesideIt`.

## Continuous typing across bounded log segments (2026-12-27)

- The first full event budget stopped recording until the controller reloaded. FullKeyboard now supplies a
  save callback with the original consent generation on MemoryStore.queue. Core switches between steps at
  192 KiB estimated events, leaving room under the 1 MiB ceiling for the last step and for overlapping saves.
  A step that fits only by itself moves intact. An oversized step marks a cut and consumes one index.
  Touch indices span the recording. A new identity retires old ranking requests.
- Each checkpoint has a stable recording ID, a zero-based segment number and a starting step offset. Its
  padded file suffix orders equal dates. Eviction scans sizes and timestamps without caching resource
  values for hundreds of URLs. Preserve the locked generation check, exclusion from backup, 64 MiB cap,
  deletion of queued writes, private-field shutdown, opt-in and explicit sharing.
- Repeating learned memory would fill the store and resetting a corrector mid-word would change replay.
  Continue the existing snapshot budget and change detection. Each file starts its own delta chain.
  Continuation headers carry setup and model metadata with empty placeholder memory for a missing prefix.
  Only a disconnected replay uses that opening. Never infer that unrecorded memory was empty.
- Export streams contiguous steps into one session, shifting ranking and omission indices. A cut or a
  missing number or offset starts a separate session and both tools warn. Keep one engine, field and clock
  through each uninterrupted run. Keep pre-segmentation logs and version 1 shares readable.
- A first segment with nothing typed is not saved unless a second one follows it. A keyboard only opened and closed
  would otherwise write its copy of the learned words each time and evict real typing.
- Guarded by SessionArchiveTests (3,000 words, replay, budgets, dropped and crossing steps, late samples,
  a keyboard opened without typing),
  SessionLogsTests (joining, eviction, revocation and deletion), KeyboardViewTouchTests (late release)
  and scripts/test_typing_report.py (word count, gaps, memory warnings and masking).

## The typing log gives way when memory runs low (2026-12-27)

- **What was:** the log recorded whatever memory iOS left the keyboard. With some 3,500 learned words it added 18 to
  24 MiB at its peak on Linux, nearly all while saving those words, and iOS ends a keyboard on smaller iPhones at
  60–90 MB. No such end was seen yet.
- **What changed:** `SessionLog.Room` decides from `KeyboardMemory.available`. From 40 MB everything is logged, from
  16 MB the typing without the learned words (about 1 MiB more than no log). Below that a recording doesn't start, and
  one going on stops at its next segment. A save in between with less than 40 MB leaves the learned words out, also
  from a file that had them, and marks them as not recorded. A memory warning stops the log until the keyboard loads
  again, with one last save without the learned words (under 1 MiB). A stopped log is marked `"cut":"memory"`, which
  `scripts/typing-report` explains. A step still going on when the log stops is left out, so the rest replays.
- **Must not break:** typing goes on unchanged when the log stops, and typing already saved stays. The simulator says
  0, which means unknown and logs everything. The 40 and 16 MB are estimates until measured on a device.
- **Guarded by:** `SessionArchiveTests.lowMemory…` and `stoppingInsideAStepLeavesThatStepOut`,
  `SessionLogsTests.aRecordingStoppedForMemorySharesAloneAndBetweenOthers` and
  `test_memory_omissions_and_limits_are_attributed_without_exposing_text`.

## The paste offer names no kind while its words are read, and a used copy stays used (2026-12-27)

- **What was:** a formatted copy was offered as "Formatted Text" until its words were read, and kept that name when the
  read came back empty. Ordinary words from a browser start as formatted too, so the name showed often. Hiding the
  keyboard also forgot which copy it had offered, so one already pasted, or typed past, came back in every empty field.
  `docs/design.md` says it doesn't come back.
- **What changed:** until the words come the offer says only "Paste", and still shows at once and takes a tap. An empty
  read is tried again at the next change in the field or touch on the offer. `UsedPasteOffer` keeps the last used copy's
  change count in the keyboard's own defaults, because another app runs another keyboard process.
- **Must not break:** a copy nobody used is still offered when the keyboard comes back, and the same words copied again
  are a new copy. The menu's Paste and the clipboard history still reach a used copy. A formatted copy with no text at
  all keeps its name, since no words will come. Change counts can start over with the device, so a new copy could
  match the used one's count once and go unoffered; the menu's Paste still has it.
- **Guarded by:** `KeyboardControllerTests.anOfferWhoseWordsAreStillReadSaysOnlyPaste`,
  `wordsThatCameBackEmptyAreReadAgainAtTheNextEvent` and `aUsedCopyIsNotOfferedWhenTheKeyboardComesBack`.

Rejected: hiding the offer until its words are read. It breaks the 2026-12-22 rule that a formatted offer shows at once.

## The menu remembers the copy it pasted (2026-12-27)

- With the menu open on A, Paste could insert B before the clipboard notification arrived. The next render
  marked A used and offered B again in the next empty field. In `FullKeyboardViewController.swift`, the menu
  and offer now check the same change count through the read and record it on success, before clearing the
  offer. A changed read must consume neither copy. The menu must still paste B again when its offer is gone.
- Guarded by `KeyboardControllerTests.theMenusPasteUsesTheCopyThatArrivedWhileItWasOpen`.

## A hidden offer does not reread the clipboard on each edit (2026-12-27)

- If the first preview returned empty in a field already holding text, `engine.copied` stayed set. Each
  subsequent edit after an empty answer could queue another text read and preview, though neither could show.
  `FullKeyboardViewController.readMissingWords` now keeps the pending change until the engine can offer it
  or the menu is shown. Keep the first read, the next event for a visible offer and the menu's Paste.
- Guarded by `KeyboardControllerTests.missingWordsWaitWhileTheFieldHasText`.

## Deleting in an empty field does not use a copy (2026-12-27)

- Delete and delete-word passed an empty string through `TypingEngine.write`, clearing the offer even when
  the field stayed empty. The controller then remembered the copy as used across appearances. In
  `TypingEngine.swift`, consume an eligible offer only for a nonempty insertion. Keep forwarding deletes
  to the host and keep a genuinely typed-past or pasted copy dismissed after erasing the text.
- Guarded by `PasteOfferTests.deletingInAnEmptyFieldDoesNotUseTheCopy`.

## The image offer's test stays with its host (2026-12-27)

- `KeyboardControllerTests.clipboardOfferRecoversTextInsertionAndShowsAnActualImage` failed now and then, also before
  the paste offer changes. Another test says its host left, which every keyboard in the process hears. That drops the
  drag's items while the last drawn image stays on screen, and the test then found the image without them. It now
  keeps its keyboard out of that notice with `staysWithItsHost`, as the other tests that wait do. No app code changed.
