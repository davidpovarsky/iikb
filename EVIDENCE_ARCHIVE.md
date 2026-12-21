# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `fix/niv-context-7e1d1da3` |
| Parent commit | `fff70fe8b386917f6c61021a7f800f895ab08a23` |
| Files offloaded | 9 (26,105 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/iikb/fix__niv-context-7e1d1da3/evidence.tar.zst` |
| Archive SHA256 | `0abd55fa1e9e232d8ef6b45d6c5719ce3387e78b4df39cda4d63292196805af2` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/iikb/fix__niv-context-7e1d1da3/MANIFEST.tsv` |

Restore any offloaded file: `git checkout fff70fe8b386917f6c61021a7f800f895ab08a23 -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/iikb/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
