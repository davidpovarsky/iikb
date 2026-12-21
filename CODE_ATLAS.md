# iikb · מפת קוד וקטלוג מאגר

<!-- code-atlas-live-sync-20261221 -->
## קטלוג חי לענף הנוכחי (`fix/niv-clipboard-budget-yael-v4-7e1d1da3`)

- **מאגר:** `davidpovarsky/iikb` · **ענף:** `fix/niv-clipboard-budget-yael-v4-7e1d1da3` · **בסיס מסונכרן:** `7a9cf9c9c394` · **תאריך סנכרון:** `2026-12-21`
- **סה״כ נתיבים במעקב (אחרי ניקיון):** `1,510` · **תיקיות קוד:** `138`
- **קבצי הקטלוג החי:** [תיקיות מימוש](.github/code-atlas/current/MODULES.md) · [עץ מלא](.github/code-atlas/current/TREE.txt) · [מפתח נתיבים](.github/code-atlas/current/paths.tsv) · [הצהרות קוד](.github/code-atlas/current/symbols.tsv)
- **כללי נקיות וראיות:** [`EVIDENCE_ARCHIVE.md`](EVIDENCE_ARCHIVE.md) · [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml)

### עץ ברמה העליונה (fix/niv-clipboard-budget-yael-v4-7e1d1da3)

```text
  .claude/  (19)
  .git-blame-ignore-revs
  .github/  (9)
  .gitignore
  .oxfmtrc.json
  .swift-format
  AGENTS.md
  ARCHITECTURE-proposal.md
  App/  (77)
  CLAUDE.md
  Config/  (4)
  Controls/  (5)
  EVIDENCE_ARCHIVE.md
  HEBREW-LAB.md
  Keyboard/  (4)
  LICENSE
  PROGRESS.md
  Package.resolved
  Package.swift
  Packages/  (780)
  README.md
  TestFlight/  (2)
  Tools/  (10)
  UITests/  (37)
  android/  (130)
  brand/  (69)
  bun.lock
  bunfig.toml
  ci_scripts/  (3)
  copy/  (3)
  docs/  (16)
  extensions/  (2)
  mac/  (1)
  oxlint.config.ts
  package.json
  project.yml
  scripts/  (233)
  server/  (3)
  shots/  (3)
  simulators/  (2)
  sources/  (2)
  tsconfig.json
  web/  (75)
  xtool.yml
```

### התפלגות נתיבים (fix/niv-clipboard-budget-yael-v4-7e1d1da3)

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| מימוש | 620 | `App/AppBackup.swift` · `App/AppDelegate.swift` |
| משאבים ונכסים | 374 | `.git-blame-ignore-revs` · `.gitignore` |
| בדיקות | 170 | `Packages/KeyboardModules/Tests/KeyboardCoreTests/AlphabetTests.swift` · `Packages/KeyboardModules/Tests/KeyboardCoreTests/ArchitectureTests.swift` |
| תיעוד | 98 | `.claude/skills/verify/SKILL.md` · `.claude/skills/verify/features/README.md` |
| שירותים וליבה | 92 | `Packages/KeyboardModules/Sources/FullKeyboard/NivCloudClient.swift` · `Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewExtraEngines.swift` |
| מסכים וממשק | 83 | `App/Design/Components.swift` · `App/Dictionary/VocabularyView.swift` |
| בנייה וכלים | 42 | `.github/actions/mac/action.yml` · `.github/workflows/android-proof.yml` |
| מודלים וחוזים | 31 | `Packages/KeyboardModules/Sources/KeyboardCore/Correction/LanguageModel.swift` · `Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift` |
<!-- /code-atlas-live-sync-20261221 -->

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים (`git status --short --branch` ו־`git rev-parse HEAD`).
2. קראו את `AGENTS.md` / `CLAUDE.md` ואת `EVIDENCE_ARCHIVE.md` לפני הוספת קבצים.
3. שמרו על הפרדת Upstream/Downstream; אל תשמרו ראיות, לוגים או `.xcresult` בתוך המאגר (שמרו תחת `/mnt/development/projects/agent-evidence/iikb/` או `.reports/`).
4. ודאו שכל קובץ קוד חדש רשום ב־`Package.swift` / `.xcodeproj` / מניפסט הבנייה המתאים.
