# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Offload date | 2026-12-15 |
| Branch | `development/niv-product-v5-e7c1ae98` |
| Last commit that still contained the offloaded files | `ddb97172ad8a6e57830478b3e9c653f65153a602` |
| Files offloaded | 9 (26,105 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261215/iikb/development__niv-product-v5-e7c1ae98/evidence.tar.zst` |
| Archive SHA256 | `874c6d69d61a789c132410b287de20b204554b8eb9ad8fd2caef897198eca851` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261215/iikb/development__niv-product-v5-e7c1ae98/MANIFEST.tsv` |

Restore a file: `git checkout ddb97172ad8a6e57830478b3e9c653f65153a602 -- <path>` (history is unchanged), or extract the archive.

Files that are referenced by code, scripts, CI workflows, Xcode/SPM manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project were kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/<repo>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` enforce this.

`CODE_ATLAS.md` maps describe their recorded reference versions; offloaded evidence paths listed there
are available at the commit above.

<!-- hygiene-guard-v2-20261221 -->
Guard upgraded on `2026-12-21`: `.github/workflows/evidence-hygiene-guard.yml` now enforces cleanliness on both `pull_request` and `push` (blocking new evidence/logs, `* (2).*` duplicates, and new top-level case collisions).

<!-- hygiene-guard-v2-20261221 -->
Guard upgraded on `2026-12-22`: `.github/workflows/evidence-hygiene-guard.yml` now enforces cleanliness on both `pull_request` and `push` (blocking new evidence/logs, `* (2).*` duplicates, and new top-level case collisions).

<!-- hygiene-guard-v2-20261221 -->
Guard upgraded on `2026-12-23`: `.github/workflows/evidence-hygiene-guard.yml` now enforces cleanliness on both `pull_request` and `push` (blocking new evidence/logs, `* (2).*` duplicates, and new top-level case collisions).

<!-- hygiene-guard-v2-20261221 -->
Guard upgraded on `2026-12-23`: `.github/workflows/evidence-hygiene-guard.yml` now enforces cleanliness on both `pull_request` and `push` (blocking new evidence/logs, `* (2).*` duplicates, and new top-level case collisions).
