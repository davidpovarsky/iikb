# scripts

Start with the [root guide](../AGENTS.md). Read a script’s header before running it. Some commands publish, drive a device or use a real account even without arguments.

## Simulators

Use GitHub’s Macs for simulator CI, never Bassim’s. `scripts/ci '<command>'` pushes the entire checkout to a temporary branch, including new files Git would add. Put environment assignments inside the quotes. **Exception** — `scripts/ci scripts/verify` tests remote main.

| Goal | Command or evidence |
| --- | --- |
| Appearance | `scripts/ci 'scripts/stage menu'` returns light and dark images and outlines under `shots/raw/stage/`. |
| UIKit behavior | `scripts/ci scripts/test`. Use the installed extension for held keys, real swipes and host behavior. See [verify](../.claude/skills/verify/SKILL.md). |
| Geometry | `scripts/ci 'scripts/sim duo v1'` or replace `duo` with `all`. Run `uv run --with pillow --with numpy --with scipy scripts/shotdiff.py v1`. |

Expo bills by the minute. Check upload availability before starting. `scripts/expo shots` stops its simulator. End a manual session with `scripts/expo stop`.

## scripts/replay

`scripts/replay session.json` can print private field text. Adding a case name writes a fixture with this checkout’s outputs. Use only made-up typing recorded for the test. Verify the expected behavior before committing the fixture.

## scripts/eval

Tune on dev. Report test aggregates. Keep private data and logs out of Git. Never inspect held-out examples while changing what they score or edit them to fit a result.

- Run `scripts/eval` for correction or prediction changes. `scripts/ci scripts/eval` adds Apple’s baseline. If scores move, beat the baseline and update `scripts/eval.expected` in the same commit.
- Run `scripts/eval owner`, `scripts/eval languages` and `scripts/eval swipe` separately. Keep owner data on this Linux box. Use fixed windows and pre-window memory and network. Check finished text with and without apostrophe effects. Never tune on How We Swipe.

## Dictation

- `scripts/voiceloop` can print private text. Replay with the settings, Dictionary and memory from the time of dictation. Use labelled recordings or verified references for error rates. A difference from final text may just be a later edit. Exclude uncertain references.
- `scripts/clean` checks the model even when the app uses rules. `scripts/rivals` sends uncached clips to competitors and temporarily clears Aqua account settings. Keep its held-out cases, recordings and results out of Clean development. Have an independent author write new cases and answers blind before rule changes.

## scripts/phone

`scripts/phone` batches changes to fetched `origin/main` over ten minutes. It runs `gate`, `formats` and `clean`. Only gate cases already failing on the offered build are exempt. The link shows publication. A device build number confirms installation.

- Use Swift 6.4 and [Bassim’s xtool fork](https://github.com/AVGVSTVS96/xtool) to preserve the bundle and App Group IDs. Install the Darwin SDK with `xtool sdk install --slim` and sign in with `xtool auth login`. Never rebuild xtool during other builds or revoke the Mac’s certificate. The Mac signs via `scripts/resign`.
- Keep `Config/xtool/` in sync with `project.yml`. Preserve `-ObjC` for the keyboard principal class, `-u _main` for Controls and `-isysroot` for the SDK version. Linking below iOS SDK 27.1 gives the Duo the old phone layout.
- Set `url=` in untracked `Config/link` to the tailnet HTTPS address serving `~/.local/share/iikb/link`. Only roll back at Bassim’s request. `scripts/rollback` swaps the link and hangar, which can install automatically. Running it again goes forward. Revert the commit too. See [backup and restore](../docs/backup.md).
- Xcode Cloud builds TestFlight from `beta`. Check `scripts/beta-cut` before changing tester notes or moving the branch.
