# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `fix/niv-clipboard-budget-yael-v4-7e1d1da3` |
| Parent commit | `7a9cf9c9c3941326f64b586295508e5a7dc6c854` |
| Files offloaded | 7 (5,601 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/iikb/fix__niv-clipboard-budget-yael-v4-7e1d1da3/evidence.tar.zst` |
| Archive SHA256 | `1e57d6b8b845422141d146d5126bbffec93960fd8c5eaacf1f6e6523ab1a67e7` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/iikb/fix__niv-clipboard-budget-yael-v4-7e1d1da3/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 7a9cf9c9c3941326f64b586295508e5a7dc6c854 -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/iikb/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
