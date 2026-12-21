# iikb · מפת קוד וקטלוג מאגר

<!-- code-atlas-live-sync-20261221 -->
## קטלוג חי לענף הנוכחי (`distribution/niv-action-settings-ui`)

- **מאגר:** `davidpovarsky/iikb` · **ענף:** `distribution/niv-action-settings-ui` · **בסיס מסונכרן:** `c136880143b2` · **תאריך סנכרון:** `2026-12-21`
- **סה״כ נתיבים במעקב (אחרי ניקיון):** `8` · **תיקיות קוד:** `2`
- **קבצי הקטלוג החי:** [תיקיות מימוש](.github/code-atlas/current/MODULES.md) · [עץ מלא](.github/code-atlas/current/TREE.txt) · [מפתח נתיבים](.github/code-atlas/current/paths.tsv) · [הצהרות קוד](.github/code-atlas/current/symbols.tsv)
- **כללי נקיות וראיות:** [`EVIDENCE_ARCHIVE.md`](EVIDENCE_ARCHIVE.md) · [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml)

### עץ ברמה העליונה (distribution/niv-action-settings-ui)

```text
  .github/  (1)
  .gitignore
  AGENTS.md
  CLAUDE.md
  EVIDENCE_ARCHIVE.md
  Package.swift
  Sources/  (2)
```

### התפלגות נתיבים (distribution/niv-action-settings-ui)

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| תיעוד | 3 | `AGENTS.md` · `CLAUDE.md` |
| בנייה וכלים | 2 | `.github/workflows/evidence-hygiene-guard.yml` · `Package.swift` |
| מסכים וממשק | 2 | `Sources/NivActionSettingsUI/ActionSelectionRows.swift` · `Sources/NivActionSettingsUI/OrderRows.swift` |
| משאבים ונכסים | 1 | `.gitignore` |
<!-- /code-atlas-live-sync-20261221 -->

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים (`git status --short --branch` ו־`git rev-parse HEAD`).
2. קראו את `AGENTS.md` / `CLAUDE.md` ואת `EVIDENCE_ARCHIVE.md` לפני הוספת קבצים.
3. שמרו על הפרדת Upstream/Downstream; אל תשמרו ראיות, לוגים או `.xcresult` בתוך המאגר (שמרו תחת `/mnt/development/projects/agent-evidence/iikb/` או `.reports/`).
4. ודאו שכל קובץ קוד חדש רשום ב־`Package.swift` / `.xcodeproj` / מניפסט הבנייה המתאים.
