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
