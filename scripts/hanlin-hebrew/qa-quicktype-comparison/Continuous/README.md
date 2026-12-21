# Continuous installed Apple/Niv collection — v1

## Delivery status

This is new local source and frozen synthetic input, **not an installed quality result**. No Mac write, build, simulator mutation, Swift compiler invocation, or product test was performed by Noa. Local Swift is unavailable. Native compilation and execution belong to Shani after the shared capacity/ownership admission.

Original QA37 remains intact. The only existing file changed is `App/App.swift`, whose app entry point selects the new host only when `NIV_AB_CONTINUOUS=1`. Without that variable, the original host remains selected. The recovered original `App.swift` is 2,924 bytes, SHA256 `aec35ee810266a8f39c43a5d2ff2fc3d393ff78f97e41af3b7f67d672b966bf9`. Original `QuickTypeComparison.swift`, `cases.json`, generated samples, project.yml and original tests are untouched. Existing project.yml uses Swift language mode 5.0 and includes all `App` and `Tests` sources; no project edit is needed for the two new Swift files.

## New files

- `App/NivContinuousHost.swift`: a fresh, empty, focused UITextView for the entire stream. It never replaces text between words. A host receipt binds the run, fixture, instance, focus request and keyboard appearance.
- `Tests/NivContinuousComparison.swift`: actual coordinate taps on the observed installed keys; exact field readback; successful AX snapshots; raw candidate slots; monotonic tap/snapshot timestamps; complete JSONL and before/after screenshots.
- `protocol-v1.json`: raw format and external preflight contract coordinated with the strict scorer.
- `prepare_xctestrun.py`: adds the exact fixture and preflight bytes to a **copy** of an already built xctestrun. It does not build or execute anything and does not print input text/base64.
- `preflight.template.json`: deliberately unverified and unusable as-is. Every evidence field must be produced from the actual prepared device and installed binaries.
- `fixture-freeze.json`: metadata and hashes for all eight new synthetic streams. It contains no target text.

The source patch excludes confirmation contents and the private one-time generator. Treat `fixtures/confirmation/` and `make_synthetic_fixtures.py` as blinded material; the engine editor must not inspect them or confirmation raw logs while tuning. No old held-out/fresh120 contents were read to create these streams.

## Frozen input and execution matrix

There are four development streams and four separate confirmation streams: modern Hebrew, mixed Hebrew register, Torah Hebrew, and English. Each split has 144 words. Development has 790 planned physical actions and 497 observations; confirmation has 806 actions and 503 observations. Development includes 11 explicit delete repairs; confirmation includes 10. Other deliberately mistyped words are committed by a real space to measure actual correction outcomes. The metadata file gives exact per-stream counts and hashes. At the required full-window sampling, development has 353 bar windows (529.5 seconds of observation budget per complete four-domain pass); confirmation has 359 (538.5 seconds). Apple/Niv cold/warm over both splits therefore has a 71.2-minute observation-window floor before tap, AX-overrun and build overhead. Allocate individual fixture/phase runs under the original Native limits; this estimate is not a measured runtime or permission to increase a timeout.

For each chosen stream, collect Apple cold, Apple warm, Niv cold and Niv warm. Use two **dedicated synthetic iPad simulators of the same model and OS/build**, with one variant assigned to each. Keep canonical settings equal. Run serially under the Native allocation. This v1 matrix is observer-paced continuous typing, not a maximum-speed typing benchmark. Each word retains the real preceding field context; the field is not reset until a new run.

The primary frozen streams contain no `pick` actions. Their fixed physical input sequence is identical for Apple/Niv. The collector supports a fixed candidate pick and records the actual field change, but an absent requested candidate makes such a scripted run incomplete; it must not become a quality PASS. An adaptive “pick target if present, otherwise type” policy would need its own future protocol and expanded action trace. **No suggestion-use keystroke savings are measured by these v1 streams.** `referenceKeystrokes` is the frozen cost of correctly typing the intended plain text, including spaces; actual count can exceed that baseline because of deliberate repairs.

## Native preparation, before starting XCTest

1. Confirm ownership, capacity, exact Niv source/build and two dedicated iPads with no personal data. Build/install the chosen Niv variant and this QA host through the approved Native route. Do not infer installed source from the checkout alone: retain the build receipt tying the installed app/extension binary SHA256 values to the exact source SHA and build number. Apple sourceSHA identifies this QA harness; Apple implementation identity is its actual OS version/build, not a fictitious source checkout.
2. Select the correct keyboard and language on each dedicated device. Use English system UI for the Apple AX selectors (`Typing Predictions`, `space`, `delete`), and retain that locale in the settings receipt; keyboard input language is still Hebrew or English as specified. Set predictive on, capitalization off, session logging off, cloud mode as declared, and autocorrection according to the chosen paired condition. Niv Hebrew modes map to modern/mixed/sacred; English uses off. Retain a settings receipt showing actual OS settings, host input traits and Niv settings as loaded by the installed extension. `settingsEvidenceSHA256` hashes that retained receipt. A chosen value in a JSON template alone is not evidence.
3. For **cold**, perform and verify the actual variant-specific learning reset. Retain its timestamp and receipt hash. Niv field clearing is not a memory reset: its app reset path and `MemoryStore` reset token must reach the extension. Apple must receive its real keyboard dictionary reset on the dedicated synthetic device. Do not label a run cold from a newly empty text view alone. For **warm**, preserve the original reset evidence and the preceding complete cold run on the same device with the same frozen fixture. Do not reset memory between cold and warm.
4. Launch a fresh QA host instance with the environment below, after settings/reset are complete. The app starts an empty field and requests focus once. The test later **attaches to this already foreground instance**; it does not call launch, activate, switch keyboards or change language.

```text
NIV_AB_CONTINUOUS=1
NIV_AB_RUN_ID=<new unique ID for this one variant/phase/fixture>
NIV_AB_FIXTURE_ID=<frozen fixtureID>
NIV_AB_PHASE=cold|warm
NIV_AB_LANGUAGE=he|en
NIV_AB_HEBREW_MODE=modern|mixed|sacred|off
NIV_AB_AUTOCORRECTION=1|0
```

For a `simctl launch`, the Native runner supplies these as `SIMCTL_CHILD_NIV_AB_...` environment variables. Do not put the fixture text or base64 into shell logs. The Native owner controls the actual launch command and resource allocation.

5. Read the new QA app-container receipt at `Library/Application Support/niv-ab-host.json`. Its schema is `niv-installed-ab-host/1`; capture `hostInstanceID`, `runID`, `fixtureID`, language/mode/phase, `focusRequestedAtEpochMs`, `keyboardShownAtEpochMs`, host autocorrection and focus. Confirm the field is still empty and the keyboard is installed/visible. For Niv, read the actual App Group `Library/keyboard-access-observation.json`. It must show `fullAccess=true` and `groupAvailable=true`, and the receipt must belong to the current extension appearance. The extension publishes in `viewWillAppear`; that can precede the host's `keyboardDidShow`. Therefore the fresh lower bound is the host **focus request**, not didShow: focusRequest ≤ extensionAppearance ≤ accessReceipt ≤ verifiedAt, and focusRequest ≤ keyboardShown ≤ verifiedAt. Retain the original access bytes and their SHA256. Permission UI alone is insufficient.
6. Build the concrete preflight from these observations. `verifiedAtEpochMs` must be current (the collector accepts at most five minutes), `hostInstanceID` and both host timestamps must exactly match the still foreground host, and `deviceUDID` must match the test runner's simulator. For Apple set `fullAccess` and `extensionBinarySHA256` to JSON null. Default selection proof stays false/null unless there is external evidence that an AX selected trait actually means the word space will commit for this exact variant/settings/build. A selected/focused visual item by itself is not proof.
7. For warm, also bind `previousRunID`, `previousStatus=complete`, the same `previousFixtureSHA256`, and `previousTerminalSHA256`. Hash the **exact original terminal JSON UTF-8 bytes**, excluding the `NIV_AB_JSON|` prefix and line ending; do not reserialize JSON before hashing. The scorer must receive the preceding cold raw run to verify this claim.

If any preparation gate is absent, preserve the actual error and stop that run. Do not fabricate observed empty bars, call a failed warm predecessor complete, or raise the capture budget to get a pass.

## Binding inputs and executing the existing UI-test target

Build-for-testing uses the existing `NivQuickTypeQA` scheme and `QAHarnessUITests` target. Its new test methods are:

```text
QAHarnessUITests/NivContinuousComparison/testAppleContinuous
QAHarnessUITests/NivContinuousComparison/testNivContinuous
```

After the real preflight exists, the Native owner runs this local helper beside the built products:

```sh
python3 prepare_xctestrun.py \
  --fixture /absolute/frozen/fixture.json \
  --preflight /absolute/current/preflight.json \
  --xctestrun /absolute/products/original.xctestrun \
  --output /absolute/products/current-run.xctestrun
```

The output xctestrun must be in the same directory as its input so `__TESTROOT__` references remain correct. The helper refuses overwrites and ambiguous test configurations. It adds only runner `EnvironmentVariables`; it does not replace launch arguments, settings, test-timeout limits or unrelated targets.

Use the already approved `xcodebuild test-without-building` route with this xctestrun, the correct dedicated simulator destination, parallel testing disabled, and exactly one `-only-testing:` identifier above. Use unique result-bundle/log paths for each run. Do not invoke the legacy test method by accident or run both variants on a single device. Do not add sleeps, retries, larger timeouts, `|| true`, automatic keyboard switches or a background poller. A test launching failure or stale foreground instance is evidence of an incomplete run, not permission to substitute the original37 results.

## Raw collection semantics

Every physical action records actual key identifier, label, frame, tap start/end uptime nanoseconds, before/after field and, for a fixed pick, selected text. A key tap that leaves the field unchanged fails explicitly. The next action requires the field to equal the prior actual readback. Prefix/typo observations require the current word to equal their declared typed prefix. Next-word observations require an empty field or trailing space.

An AX capture error remains `unavailable`, never an observed empty array. Niv requires all three visible slot elements, including empty/disabled ones. Apple requires a uniquely visible `Typing Predictions` container and one to three recognized visible button slots, including blank slots. Zero recognized button nodes is unavailable, not an observed empty bar. An enabled slot without an accessible label is ambiguous. An observed empty set requires recognized disabled blank slot nodes and, for Apple, no other nonempty descendant labels. Every nonempty nonbutton descendant label must be accounted for by a recognized slot label; a mixture of recognized buttons and unrecognized candidate-like text fails explicitly. Each sample retains the complete bar subtree structure (types, IDs, raw labels, frames and enabled states) separately from the scored candidate list. Candidate slots are ordered by physical x-coordinate. Empty slots retain their position gaps. This visual order is not score rank; `rank` is null. Raw labels, enabled and selected states are retained. Only an explicitly quoted matching prefix is labeled literal; an unquoted literal-looking value is not silently removed. Niv exposes no literal-kind metadata, so its kind is unknown. Frozen prefix/typo plans keep target distinct from prefix to prevent a literal from fabricating a target hit.

Bar observation samples throughout the original **1,500 ms start budget**, using only natural synchronous AX snapshots and no sleeps or retry wrapper. It never stops at an early equal pair. Every successful sample and its raw bar structure is retained, including an early equal pair followed by a later change. At the end, the final identical suffix must contain at least two successful samples, equal in field, candidates, default-selection metadata and bar structure. `stableObservedAtNs` is the first snapshot's end time in that final suffix.

`windowStartNs`, `windowDeadlineNs`, `windowEndNs`, `budgetNs` and `overrunNs` make the boundary explicit. Every AX request starts before `windowDeadlineNs = windowStartNs + 1500000000`. The final synchronous call may finish beyond the deadline because XCTest cannot cancel it; it is retained and the overrun is measured rather than hidden. No additional call starts at or after the deadline. A successful full window requires the final sample to reach the deadline; if only processing overhead crosses it, the collector fails that capture instead of adding a late request. This is finite **observed stability**, not proof that no later update can arrive. The window and capture cost are reported independently; this does not raise the original observation budget.

The scorer should report input-end-to-stable and input-start-to-stable bounds plus snapshot durations/gaps. These are installed UI observations, interval-censored by XCTest/AX and its idle behavior; they are not engine-only execution time. Initial next-word observations have `inputCause=initial` and are excluded from latency. Commit observations read the actual field after the real space; they have no bar timing or ranking metric.

Each run emits `NIV_AB_JSON|<JSON>` plus a complete retained JSONL XCTest attachment. Complete means the exact planned action/observation coverage was collected, never that quality passed. Failed capture/input/identity gates produce a failed terminal and no valid paired quality score. Retain original xcresult, raw log, exact fixture/preflight and hashed evidence files with the source/build identity.

## Interpretation and remaining gates

- Use the strict structured scorer with expected Niv source SHA and the full frozen fixture. Require exact record coverage, input continuity, paired settings/model/OS/phase, different dedicated device IDs, actual receipts and terminal completion.
- Report displayed selectable-set hits separately from rank metrics. Without proven rank/default semantics, top1/MRR remain unavailable. A physical leftmost item is not a prediction rank.
- Compare actual committed text against intended text for word/character errors and correction outcomes, retaining both successes and errors. Do not delete missing rows or pair only survivors.
- Cold/warm comparison measures repeated-stream adaptation on the same synthetic stream, not generalization to unseen input. Confirmation is a separate blinded quality check and remains frozen while the engine is edited.
- The new streams measure actual continuous input, completion availability, typo suggestions, actual space commits, explicit deletes and observed UI timing. They do not yet measure unconstrained rapid typing, adaptive suggestion acceptance, physical-device latency, speech/emoji input, or proprietary Apple ranking scores.
- Native compile, installed execution, exact settings/FullAccess/reset/build receipts, strict paired results and the broader project's acceptance gates are still required. Original37 and Core757 remain complementary regressions; neither substitutes for this installed evidence.

## Frozen-byte CI integrity

The four public development JSON files are excluded individually from automatic
formatting, as the existing 37-case and host calibration inputs already are.
Their exact byte counts and SHA-256 values are checked in CI by:

```sh
python3 scripts/hanlin-hebrew/qa-quicktype-comparison/Continuous/verify_frozen_development.py
```

The freeze manifest and unverified preflight template may be formatted without
changing their JSON values. Confirmation metadata stays in the manifest; the
verifier never opens or requires private confirmation files. Do not reformat or
re-freeze a stream to make a check pass.
