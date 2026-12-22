# Fork decisions

Where Niv, the Hebrew line of this fork, deliberately differs from upstream iikb, and why. Read this before changing or
reverting one of them, and before the next upstream merge. "Reason not recorded" means the behavior was kept as it was
found and nobody wrote down why.

## Missing fixes gathered from every recent branch (2026-12-23)

At the owner's request all branches, pull requests and local copies since 2026-12-08 were compared with the Hebrew line
at `f3584cab`. What was missing is merged here. The reasons below are from the commits and code.

From GitHub: pull requests 17, 20, 21 and 22, and two later commits for 20 that were only on
`sync/gcp-preserve-20261221/niv-upstream04-picker-20261220`.

- **The typing log's privacy text is looked up before the device name goes in.** The other way round the key never
  matches, and Hebrew users see the text in English.

From a local candidate on the Mac (`4ab3d51f`, and `19949f12` beside it) that never reached GitHub:

- **What may be saved in the typing log is decided by a generation token under a file lock.** A session still being
  saved could return after it was deleted or the log was turned off. An older opt-in could also bring deleted sessions
  back. Consent therefore changes only through `SettingsStore.setSessionLog`, never by saving a settings snapshot.
  Guard: `SessionLogsTests`.
- **A dictation stays listed until its saving is acknowledged, and a deleted one stays deleted.** Guard:
  `TranscriptFeedTests`.
- **A keyboard with Full Access also reads the shared reset token.** Otherwise it saves its old memory over a reset made
  in the app. Guard: `MemoryStoreTests.aSharedResetInvalidatesStaleSavesAndSurvivesLosingFullAccess`.
- **Turning cloud prediction off removes its suggestions at once.** They used to stay until the next key. Guards:
  `NivCloudPredictionTests.optOutRetiresOnlyCloudRankingsBeforeDeferredLocalRefresh`,
  `KeyboardControllerTests.cloudResetReplacesVisibleLabelsAndPreservesThePasteOffer`.
- **One earlier use of a word pair no longer lifts a rare completion above a much more common word in modern Hebrew.**
  This holds for completions the user picks, not for automatic edits or the cloud's plan. Guard:
  `ModernPrefixObservationTests`.
- **`he-context-v3` is also searched with an apostrophe where the text has a geresh.** It holds older keys written that
  way, which were never found. Only its loader does this. Guard: `LegacyGereshTests`.
- **Punctuation inside a closing quote or bracket ends the sentence for predictions**, except after an abbreviation.
  Guard: `NewlinePredictionContextTests`.
- **Spanish dictation keeps the decimal separator, and web addresses dictated into a URL field keep their case and
  escapes.** Guard: `DictationReadingTests`.
- **The keyboard's file shelf skips files that are missing or incomplete.** The app still lists them, so they can be
  removed. Guard: `MediaShelfTests.missingOrTruncatedFileStaysRemovableButIsNotOfferedForDrag`.
- **Entering a private field ends the dictation being followed**, and a kept one is not resumed there. Guards:
  `DictationDraftTests.becomingPrivateFinishesOnlyThePublicDraftOnce`,
  `DictationDraftTests.aPrivateFieldCannotResumeADraft`.

Left out:

- **Pull request 19, the diagnostics and shortcut actions (`niv-hq-7b89`), the iPad window actions
  (`niv-window-actions-20261221`), the template library intent (`bfa3d113`) and hiding the optional tabs (`c00f7df2`)**
  are features. The owner decides on them.
- **The new dictation handoff (`c9026baf`, `4ab3d51f`)** stops following a dictation when the keyboard comes back to the
  same field, which upstream does on purpose. It also conflicts with upstream's rewritten voice extension. The owner
  decides.
- **The cold context probability (`6fa4f620`), morphology, conversation, HebDB, cold signals and candidate stages** are
  experiments. The first gained one hit in 70, and its own notes leave held-out acceptance open.
- **`niv-cloud-opt-in-20261210`, `niv-host-quality-1a06208c` and `niv-settings-back-navigation`** are superseded by later
  versions already in the line. The rest of the old branches lack only a repository hygiene commit.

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

### App

- **Rows that open another page use `chevron.forward`**, which turns around in Hebrew. `chevron.right` does not.
- **Visible text says Niv where the fork already said so.** The upstream name stays in text the fork has not changed.
- **Upstream's new texts have Hebrew strings** in the two `he.lproj/Localizable.strings` files.
