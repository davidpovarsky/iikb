# iikb

An iOS keyboard (UIKit, Swift 6, iOS 26+) that types like Apple's, with its own look. Also on Android (`android/`) and the web (`web/`). The name is always lowercase: `iikb`.

Each module has an AGENTS.md beside its code. Read it before you change that module. What each module may import is set in the `Package.swift` files.

## Working here

- Everything builds on this Linux box with xtool, the simulator build included. Simulators are Expo's cloud iOS simulators, driven from here with `scripts/expo`: build here, start one in a minute, tap and screenshot with agent-device, stop it (it bills by the minute). GitHub's Actions are CI: `check` on each push (about 5 minutes), and each night the few XCUITests only the installed keyboard can pass (`scripts/verify`) and the screen comparison, never on a push.
- To look at the keyboard, shoot its stage: a stage build of the app draws the real keyboard in its own window in a named scene (App/Stage: the layers, typing, the menu, every panel, Chats, the mic's states, one-handed, the themes), from made-up data, light and dark, with nothing to turn on in Settings. A new state of the keyboard gets a scene there. Today that's on GitHub's Macs (`scripts/ci 'scripts/stage …'`, scripts/AGENTS.md "Simulators"); Expo's uploads are out until Jan 1.
- Commit straight to main. A push to main puts the build on the install link by itself, and his phone may install it automatically. Never install on his devices yourself.
- Prove a change with the `verify` skill (`.claude/skills/verify`).
- If people would notice the change in the app or keyboard, add a `Changelog:` trailer: one short line.
- The pre-push hook runs a reviewer over anything public (docs, README, TestFlight notes, Changelog lines, the app's text). Fix what it flags. Enable the hook with `git config core.hooksPath scripts/hooks`.

```sh
scripts/coretest           # KeyboardCore's tests, here (~25 s)
scripts/check              # builds everything for iPhone, here (a few minutes; one at a time)
scripts/format             # swift format
bun run check              # TypeScript: lint, format, types, tests
scripts/ci 'scripts/stage menu panel-chat'                # stage scenes, light and dark, into shots/raw/stage/ (none: all, ~20 min)
scripts/expo build && scripts/expo shots /tmp/shots menu  # the same on Expo, once its uploads are back
scripts/expo build && scripts/expo start -iikbFocus YES   # iikb on an Expo iOS simulator
scripts/expo keyboard                                     # turns iikb on there, with Full Access, and brings up its keys
scripts/expo do screenshot /tmp/x.png                      # any agent-device command on it; then scripts/expo stop
```

Every other script is described in scripts/AGENTS.md.

## Rules no check enforces

Anything a test, a type or a lint enforces is not listed here: its error message explains the fix. When an agent repeats a mistake, prefer adding a check over adding a line here.

- Keyboard behavior lives in `KeyboardCore`. `KeyboardUI` and `web/` only draw, play feedback and forward events.
- Behavior follows events (touches, `textDidChange`), not clocks.
- Held-out sets are never read while you fix what they score, and never edited to suit a result. Text used to tune something never also checks it (scripts/AGENTS.md).
- A surface is done when it holds up next to the best app for the same job (Messages for a chat, Spotlight for search). Check it in screenshots at phone size, zoomed in on the text. A new kind of view gets its own primitive, not the nearest one bent to fit.
- Key geometry is measured against Apple's in the simulator (`scripts/shotdiff.py`), never eyeballed.
- Never use a Bluetooth microphone unless one is picked in Settings › Microphone.
- Restore a backup only once the device has a build from the link.
- Comments only for a footgun from outside iikb: one `WARNING:` line, with a link if there is one. Tests have no fixed sleeps, doubles, retries or raised timeouts.
- Behavior is tested in process (`KeyboardCoreTests`, else `KeyboardUITests`); a UI test is only for what the installed extension alone shows (`UITests/ExtensionTests.swift`).
