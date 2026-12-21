---
name: verify
description: Prove a change to iikb works the way a user meets it, with the cheapest real check first. KeyboardCore's tests and the iPhone build run here on Linux; KeyboardUI's tests and what only the real keyboard extension shows run on GitHub's Macs' simulators; a push to main puts it on the install link and in hangar, and a change is tried on the iPhone once it has a build with it. Use before calling any change to the keyboard, the engine, the web demo or the app done.
---

# Verify iikb

## Order

1. Here, on Linux: `scripts/coretest` for anything in `KeyboardCore` (and `scripts/eval` when it changes what gets typed), and `scripts/check` for anything that builds into the app or the keyboard (the iPhone build, unsigned, a few minutes). Both must pass before a change lands.
2. Land on main the moment the change is ready. hex's pipeline hears the push and runs `scripts/phone` (its log: `journalctl --user -u 'pipeline-iikb-*'`), which prints `build <N> (main <commit>) is on the install link` and then the build each device the Mac reaches has. Quote those lines and tell Bassim what's in the build. hangar installs it by itself while his Automatic installs is on (`~/.local/share/hangar/auto.json`), and otherwise waits for his tap, so never tell him to install a build his device already has. Check on the iPhone (probes, screenshots) once its build is N or later; the same number shows in the app at Settings › About.
3. To see how the keyboard looks: `scripts/ci 'scripts/stage <scene…>'` (App/Stage's scenes, light and dark, on a GitHub Mac, into `shots/raw/stage/`), and read the shots; `scripts/expo shots <dir> <scene…>` does it on Expo once its uploads are back. To drive it, on Expo's cloud simulators: `scripts/expo start`, then `scripts/expo do <agent-device command>` to tap through the change and screenshot it, and `scripts/expo stop`. Builds are made here, so a sim is up in about a minute. No push runs a simulator: `check` (format, `scripts/coretest`, TypeScript, about 5 minutes) is a push's gate, and `scripts/verify` runs on main each night (the sim workflow's runs on main).

Behavior is tested in process, never through the real extension: in `KeyboardCoreTests` when it's KeyboardCore's (most of it), in `KeyboardUITests` when it needs UIKit, with small seams (a test's own field for the keyboard's proxy in `KeyboardControllerTests`, touches moved by hand and a hold's timer fired in `KeyboardViewTouchTests`). An XCUITest is only for what the installed extension alone can show: the keyboard coming up in an app, what reaches it through the App Group, iOS or the clipboard with Full Access (`UITests/ExtensionTests.swift`). How dictation hears is checked on the iPhone from its logs, not in a simulator.

## GitHub's Macs

`scripts/ci '<command>'` runs the command on one of GitHub's free Macs (`.github/workflows/sim.yml`) on this checkout's tree, uncommitted changes included, prints the run's link and the command's output, copies `shots/raw/` back and exits as the command did. Bassim's Mac runs no simulators; `scripts/sim` refuses anywhere but GitHub. Each run has a Mac of its own, up to five at once; while two runs wait in GitHub's queue, the next waits on this box instead, so main's check after a push goes first. `gh run view <id> --log-failed` and the run's `logs` artifact hold what a failed run left.

## Drive

`scripts/ci scripts/verify` takes main's last commit, builds once, fills the app with shots/demo's made-up transcripts, and runs KeyboardUI's package tests, then the UI tests it names (`ExtensionTests`, `FirstTapTests`, `HomeTests`, the Settings app's and the app's pages, and `UpdateTests` against a newer build on a served install link) on one iPhone Duo simulator. The other UI tests are tools their scripts run on demand (scripts/AGENTS.md), the screenshot tests among them. Each test gets 5 minutes. A UI test brings iikb's keys up with `launchWithIikb()` (UITests/IikbKeys.swift), since the simulator now and then shows Apple's keyboard, or none, after a launch. It ends with `== done, passed` and exits 0, or `== done, failed`.

Choose the relevant check. Put environment variables inside the command sent to the Mac, as in `scripts/ci 'PAGES=home scripts/sim duoapp v1'`.

| Change touches | Run | Passes when |
| --- | --- | --- |
| anything in `KeyboardCore` | `scripts/coretest` | `Test run with N tests … passed`. `TextStateStressTests` (3,000 seeded runs against a host that reports late and cut off) is one of them. |
| anything in the app or keyboard | `scripts/check` | it ends with `Wrote to …/iikb.app`. |
| the decoder, models, key map, autocorrect or what a touch types | `scripts/eval`, here (about 20 minutes; `scripts/ci scripts/eval` also scores the UITextChecker baseline), then `scripts/eval owner`, Bassim's own typing (about an hour) | they end with `EVAL matches eval.expected` and `EVAL owner matches eval.expected`. A change that moves the numbers must beat them and updates `scripts/eval.expected` in the same commit. |
| how the keyboard looks on the Duo | `scripts/ci 'scripts/sim duo <tag>'` (`KEYBOARDS=iikb`, `APPEARANCES=dark` narrow it) | `shots/raw/duo/` reads right in every pose. |
| how the app looks on the Duo | `scripts/ci 'scripts/sim duoapp <tag>'` (`PAGES=` narrows it) | `shots/raw/duo/app/` reads right in every pose. |
| `KeyboardUI`, `FullKeyboard`, `KeyboardStore` | `scripts/ci scripts/test` (`ONLY=-only-testing:KeyboardUITests/<Suite>` narrows it) | `Test run with N tests … passed`. |
| what reaches the keyboard from outside it (App Group, iOS, the clipboard) | `scripts/ci 'scripts/uitest "iPhone Duo" iPhone-Duo -only-testing:AppUITests/ExtensionTests'` (the night's `scripts/verify` also fills Transcripts) | every `Test Case … passed`, none failed. |
| voice typing (the bar's mic, `Dictation`, `Listener`'s signals) | `scripts/ci scripts/voicetest`, on demand | `VoiceTests … passed` for light and dark, and `shots/raw/voice/` shows the mic idle, listening, the typed text and the mic gone. |
| the keyboard's own dictation (`LocalDictation`, the app's microphone off) | `scripts/ci scripts/keyboardvoicetest` | `KeyboardDictationTests … passed` for light and dark, the keyboard's voice log shows it hearing sound, and `shots/raw/keyboardvoice/` shows the mic starting and recording. What it writes is checked only by `KeyboardDictationTests` in `scripts/coretest` and on the iPhone. |
| where keys sit against Apple's | `scripts/ci 'ONLY=iPhone scripts/sim all <tag>'` (add `-iikbOrientation landscape` after the tag for landscape) and `scripts/ci 'scripts/sim duo <tag>'`, then `uv run --with pillow --with numpy --with scipy scripts/shotdiff.py <tag>` | every row's top and height, and its outer keys' edges, within a point of Apple's, as near as the pixels tell, except what docs/design.md moves on purpose: the open Duo's keys, and the last row 4 shorter upright on iPhones under 415 wide. |
| Website and interactive hero | `bun run check`, `scripts/site`, then `bun run site` for local interaction | Static output in `web/dist/`. Try live typing as well as playback. |
| KeyboardCore on WebAssembly | `scripts/web` | Output in `web/.build/demo/`. The website uses its own JavaScript keyboard. |

The feature map in `features/` lists each feature, how a user reaches it, and the test that drives it.

## Evidence

Quote the summary lines each command prints: the test counts, the `EVAL` diff or match line, the UI test cases, the build on the iPhone. A proof exercises the real path (taps through the extension, the engine through `handle`), not internal setters.

## Gotchas

- The simulator merges overlapping synthesized fingers into one sliding finger, which is one more reason typing at speed is `TouchReplayTests`' (package tests).
- `scripts/eval` runs a Release build; the decoder is too slow in Debug for the numbers to finish in reasonable time.
- Taps from outside the simulator (axe, simctl) never reach a keyboard, Apple's or iikb's, and on the iPhone Duo `XCUIScreen.main` screenshots come out black in landscape and on the open screen, whose display is another of `XCUIScreen.screens`. Drive keyboards from a UI test and read key frames from `app.debugDescription`, as `AppleSplitShots` does for Apple's split (`TEST_RUNNER_IIKB_SPLIT_SHOTS=<prefix>`, `-only-testing:AppUITests/AppleSplitShots`).
