# iikb

Always lowercase. An iOS keyboard (UIKit, Swift 6, iOS 26+) that types like Apple’s, with its own look.

Read the guide in the module you change, where present. Its `Package.swift` sets the import boundaries.

- `KeyboardCore` owns behavior across iOS, Android and the WebAssembly demo. Drive it with touches and host events such as `textDidChange`. Don’t use delays to infer what happened.
- `KeyboardUI` draws, plays feedback and forwards events. `FullKeyboard` connects the extension to iOS. The [website](web/AGENTS.md) has its own JavaScript keyboard.
- Never use a Bluetooth microphone unless selected in Settings › Microphone.

## Verify

Use the [verify skill](.claude/skills/verify/SKILL.md). See [scripts](scripts/AGENTS.md) for simulator, evaluation and release details.

| Change | From the repo root on Linux |
| --- | --- |
| Swift | `scripts/format`, then `scripts/coretest` for Core and `scripts/check` for the unsigned iPhone build |
| TypeScript | `bun run check` |
| Keyboard appearance | `scripts/stage list` lists scenes. `scripts/ci 'scripts/stage menu'` uploads the checkout, including uncommitted work, to a temporary branch. |

Test behavior in process in `KeyboardCoreTests` or `KeyboardUITests`. Reserve `UITests/ExtensionTests.swift` for installed-extension behavior. No fixed sleeps, doubles, retries or raised timeouts.

Never read held-out data while fixing what it scores or edit it to suit a result. Keep tuning and evaluation text separate.

Give each new keyboard state a scene in `App/Stage/` using made-up data. Compare light and dark at phone size with the best app for the job, then zoom in on the text. Give a new kind of view its own primitive. Measure key geometry against Apple’s with `scripts/shotdiff.py`.

## Land changes

- Sign commits and commit straight to main. Enable the pre-push hook with `git config core.hooksPath scripts/hooks` and fix public review findings. For visible changes add one short `Changelog:` trailer.
- **Pushing to main can publish a build and install it automatically.** Never install on Bassim’s devices yourself. Restore a backup only after the device has a build from the install link.
- Limit comments to a one-line `WARNING:` about an external pitfall, with a link where available. Prefer a check for repeated mistakes. Keep rules enforced by checks out of agent guides.

<!-- itorah-hygiene-and-catalog-policy-20261221 -->
## Repository Cleanliness, Order & Cataloging Rules (Mandatory)

1. **Product Code, Tests & Real Docs Only (`EVIDENCE_ARCHIVE.md`):**
   - Never commit agent evidence, validation captures, QA run outputs, screenshots/videos, or logs into this repository (`evidence/`, `Evidence/`, `Verification/`, `artifacts/`, `reports/`, `docs/**/validation/`, `Documentation/Validation/`, `Documentation/QA/`, `*.log`, `*.stdout`, `*.stderr`, `*.ips`, `*.xcresult/` outside `Tests/`/`Fixtures/`/`testdata/`).
   - Store all evidence outside Git under `/mnt/development/projects/agent-evidence/iikb/<task>/` or untracked `.reports/`, and cite exact path + `SHA-256` in Asana.
2. **Branch & Structural Order:**
   - Always branch from an up-to-date, cleaned branch that already contains `EVIDENCE_ARCHIVE.md`, `CODE_ATLAS.md`, and `.github/workflows/evidence-hygiene-guard.yml`. Never branch from stale pre-cleanup commits.
   - Never commit duplicate root files (`* (2).*` such as `CLAUDE (2).md`), stray root logs/archives, or new top-level case-sensitivity collisions (`Docs/` vs `docs/`, `Scripts/` vs `scripts/`, `Tools/` vs `tools/`).
   - Keep local worktrees minimal and clean up temporary worktrees after pushing.
3. **Code Cataloging (`CODE_ATLAS.md` & `.github/code-atlas/current/`):**
   - Consult [`CODE_ATLAS.md`](CODE_ATLAS.md) and the live branch catalog ([`MODULES.md`](.github/code-atlas/current/MODULES.md) · [`TREE.txt`](.github/code-atlas/current/TREE.txt) · [`paths.tsv`](.github/code-atlas/current/paths.tsv) · [`symbols.tsv`](.github/code-atlas/current/symbols.tsv)) BEFORE broad searches or structural edits to respect module ownership and Upstream/Downstream boundaries.
   - Refresh the catalog when adding major modules, targets, or long-lived branches (`/mnt/development/tooling/bin/enforce_repo_hygiene_atlas.py`).
4. **Automated Enforcement:**
   - `.gitignore` and [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml) (running on both `pull_request` and `push`) enforce these rules. Never delete, weaken, or bypass them.
5. **Continuous Sync, Merge & Zero-Loss Rules:**
   - Commit and push scoped work to `origin` at every milestone and before ending any session or handoff; never leave unique code stranded only in local worktrees or `/tmp`.
   - Before starting work and before opening/updating a PR, run `git fetch origin` and merge the active canonical integration base (`git merge --no-edit origin/<base>`) so branches never drift.
   - Never delete a worktree unless `git status --porcelain` is clean AND exact `HEAD` SHA is verified on GitHub (otherwise preserve to `sync/<host>-preserve-<date>/<slug>`). Never force-push shared branches; merges to `main`/release and signing require explicit owner approval.
<!-- /itorah-hygiene-and-catalog-policy-20261221 -->
