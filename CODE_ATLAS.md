# Niv · מקלדת וקול

<!-- code-atlas-live-sync-20261221 -->
## קטלוג חי לענף הנוכחי (`feature/itorah-actions-niv-shared-control-20261217`)

- **מאגר:** `davidpovarsky/iikb` · **ענף:** `feature/itorah-actions-niv-shared-control-20261217` · **בסיס מסונכרן:** `7c5949fbbe46` · **תאריך סנכרון:** `2026-12-21`
- **סה״כ נתיבים במעקב (אחרי ניקיון):** `1,673` · **תיקיות קוד:** `144`
- **קבצי הקטלוג החי:** [תיקיות מימוש](.github/code-atlas/current/MODULES.md) · [עץ מלא](.github/code-atlas/current/TREE.txt) · [מפתח נתיבים](.github/code-atlas/current/paths.tsv) · [הצהרות קוד](.github/code-atlas/current/symbols.tsv)
- **כללי נקיות וראיות:** [`EVIDENCE_ARCHIVE.md`](EVIDENCE_ARCHIVE.md) · [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml)

### עץ ברמה העליונה (feature/itorah-actions-niv-shared-control-20261217)

```text
  .claude/  (19)
  .git-blame-ignore-revs
  .github/  (9)
  .gitignore
  .oxfmtrc.json
  .swift-format
  AGENTS.md
  ARCHITECTURE-proposal.md
  App/  (76)
  CLAUDE.md
  CODE_ATLAS.md
  Config/  (4)
  Controls/  (5)
  EVIDENCE_ARCHIVE.md
  HEBREW-LAB.md
  Keyboard/  (4)
  LICENSE
  PROGRESS.md
  Package.resolved
  Package.swift
  Packages/  (798)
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
  scripts/  (378)
  server/  (3)
  shots/  (3)
  simulators/  (2)
  sources/  (2)
  tsconfig.json
  web/  (75)
  xtool.yml
```

### התפלגות נתיבים (feature/itorah-actions-niv-shared-control-20261217)

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| מימוש | 635 | `App/AppBackup.swift` · `App/AppDelegate.swift` |
| משאבים ונכסים | 494 | `.git-blame-ignore-revs` · `.gitignore` |
| בדיקות | 183 | `Packages/KeyboardModules/Tests/KeyboardCoreTests/AlphabetTests.swift` · `Packages/KeyboardModules/Tests/KeyboardCoreTests/ArchitectureTests.swift` |
| תיעוד | 105 | `.claude/skills/verify/SKILL.md` · `.claude/skills/verify/features/README.md` |
| שירותים וליבה | 96 | `Packages/KeyboardModules/Sources/FullKeyboard/NivCloudClient.swift` · `Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewExtraEngines.swift` |
| מסכים וממשק | 85 | `App/Design/Components.swift` · `App/Dictionary/VocabularyView.swift` |
| בנייה וכלים | 43 | `.github/actions/mac/action.yml` · `.github/workflows/android-proof.yml` |
| מודלים וחוזים | 32 | `Packages/KeyboardModules/Sources/KeyboardCore/Correction/LanguageModel.swift` · `Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift` |
<!-- /code-atlas-live-sync-20261221 -->

[תיקיות מימוש](.github/code-atlas/MODULES.md) · [עץ מלא](.github/code-atlas/TREE.txt) · [מפתח נתיבים](.github/code-atlas/paths.tsv) · [הצהרות נבחרות](.github/code-atlas/symbols.tsv)

**בחירת גרסה** · המדריך להלן מתייחס לענף ברירת המחדל `main`. לפני עריכה השוו את ענף העבודה ואת מזהה הגרסה. המפה מתעדת את מבנה הפרויקט ואינה מעניקה הרשאות כתיבה.

מדריכים נוספים למבנים אחרים באותו מאגר

- [`release/niv-unified-b27-20261211` · b8c8b985eb](.github/code-atlas/product/GUIDE.md)

**davidpovarsky/iikb** · [עץ הגרסה](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/) · 928 נתיבים

`main` · `7510ab5f5df8e921f802aa0fb9c4f4de12d9b940`

מקור ההשוואה — [AVGVSTVS96/iikb](https://github.com/AVGVSTVS96/iikb/tree/b566de0576360f238d3ee7aaf08c98b1641b8897) · b566de0576360f238d3ee7aaf08c98b1641b8897

## משימה לדוגמה · שינוי אופן הצגת מקש עברי

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| כללי המקלדת | [`Packages/KeyboardModules/Sources/KeyboardCore`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardCore) | [`Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift) [TouchModel](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift#L23) | זהה למקור |
| רכיבי התצוגה | [`Packages/KeyboardModules/Sources/KeyboardUI`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardUI) | [`Packages/KeyboardModules/Sources/KeyboardUI/TrailView.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardUI/TrailView.swift) [TrailView](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardUI/TrailView.swift#L6) | זהה למקור |
| הרכבה | [`Packages/KeyboardModules/Sources/FullKeyboard`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/FullKeyboard) | [`Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift) [Chats](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift#L11) | נתיב משותף שהשתנה |
| בדיקות מודולים | [`Packages/KeyboardModules/Tests`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests) | [`Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift) [GifTests](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift#L7) | זהה למקור |

הפרידו משמעות מקש מצורתו. בדקו שינוי שפה, עברית עם ספרות ומקלדת צרה. הימנעו משינוי Vendor.

## איפה משלבים שינוי

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| מצב ואחסון | [`Packages/KeyboardModules/Sources/KeyboardStore`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardStore) | [`Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift) [SnippetStore](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift#L10) | זהה למקור |
| בחירה בין מצבים | [`Packages/KeyboardModules/Sources/KeyboardArbiter`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardArbiter) | [`Packages/KeyboardModules/Sources/KeyboardArbiter/include/KeyboardArbiter.h`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardArbiter/include/KeyboardArbiter.h)  | זהה למקור |
| הגדרות מארח | [`App/Settings`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/App/Settings) | [`App/Settings/SettingsPage.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/App/Settings/SettingsPage.swift)  | נתיב משותף שהשתנה |
| קול | [`Packages/Voice`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/Voice) | [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/Voice/Package.swift)  | נתיב משותף שהשתנה |
| לקוח Android | [`android/app`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/android/app) | [`android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt) [Iikb](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt#L6) | זהה למקור |

הטבלה מתארת סדר בדיקה מומלץ. הדוגמאות בתיקיות הן נקודות עיון. התאימו את השינוי למחלקה או לממשק הקיימים לאחר בדיקת הקריאות והבעלות.

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים. קראו את הוראות המאגר והוראות התיקיות החלות על הקובץ. [`AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/AGENTS.md) · [`App/AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/App/AGENTS.md) · [`android/AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/android/AGENTS.md)
2. השוו את שורות היעד למקור ולהיסטוריה. שמרו את קוד המקור ואת החוזים הקיימים. הרחבה מקומית שייכת לשכבת הפורק. נתיב חדש או שונה אינו הוכחת בעלות.
3. ודאו שהקובץ נכלל ביעד, בחבילה או ברישום הנכון. [`package.json`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/package.json) · [`Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Package.swift) · [`web/Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/web/Package.swift) · [`android/Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/android/Package.swift) · [`simulators/package.json`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/simulators/package.json) · [`web/site/package.json`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/web/site/package.json) · [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/Voice/Package.swift)
4. התחילו בבדיקה הקרובה לפעולה, שחזרו את המקרה המקורי והוסיפו מקרה גבול. [`Packages/KeyboardModules/Tests`](https://github.com/davidpovarsky/iikb/tree/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests) · [`server/backup.test.ts`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/server/backup.test.ts) · [`sources/record.test.ts`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/sources/record.test.ts) · [`UITests/BackTests.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/UITests/BackTests.swift) · [`UITests/ChatTests.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/UITests/ChatTests.swift)
5. ודאו שההפרש כולל רק את השינוי שלכם. תעדו גרסה, קבצים ובדיקות בפועל.

```sh
git status --short --branch
git rev-parse HEAD
git log -5 --oneline -- "Packages/KeyboardModules/Sources/KeyboardCore"
git diff --check
```

## עץ ברמה העליונה

```text
  .claude/  (19)
  .github/  (8)
  AGENTS.md
  App/  (63)
  Config/  (4)
  Controls/  (4)
  Keyboard/  (3)
  Package.swift
  Packages/  (321)
  TestFlight/  (2)
  Tools/  (10)
  UITests/  (44)
  android/  (130)
  brand/  (69)
  ci_scripts/  (3)
  copy/  (3)
  docs/  (15)
  extensions/  (2)
  mac/  (1)
  package.json
  scripts/  (124)
  server/  (3)
  shots/  (3)
  simulators/  (2)
  sources/  (2)
  web/  (75)
```

## אינדקס לפי שמות ונתיבים

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| בנייה וכלים | 164 | [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/Voice/Package.swift) · [`bun.lock`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/bun.lock) |
| מימוש נוסף | 270 | [`Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift) · [`Packages/KeyboardModules/Sources/FullKeyboard/Klipy.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/FullKeyboard/Klipy.swift) |
| מסכים ותצוגה | 63 | [`Packages/KeyboardModules/Sources/KeyboardUI/TrailView.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardUI/TrailView.swift) · [`App/Stats/Overview.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/App/Stats/Overview.swift) |
| רכיבי ממשק | 39 | [`Controls/MicControl.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Controls/MicControl.swift) · [`web/demo/style.css`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/web/demo/style.css) |
| מצב ובקרים | 11 | [`Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift) · [`Keyboard/KeyboardViewController.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Keyboard/KeyboardViewController.swift) |
| שירותים וגישור | 9 | [`server/backup.ts`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/server/backup.ts) · [`server/keystroke.ts`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/server/keystroke.ts) |
| מודלים וחוזים | 8 | [`Packages/Voice/Sources/VoiceModels/CleanModel.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/Voice/Sources/VoiceModels/CleanModel.swift) · [`Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Sources/KeyboardCore/Correction/TouchModel.swift) |
| בדיקות | 152 | [`Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift) · [`Packages/KeyboardModules/Tests/KeyboardCoreTests/GateTests.swift`](https://github.com/davidpovarsky/iikb/blob/7510ab5f5df8e921f802aa0fb9c4f4de12d9b940/Packages/KeyboardModules/Tests/KeyboardCoreTests/GateTests.swift) |

העץ משקף את גרסת המקור שלפני הוספת המדריך. הסיווג האוטומטי הוא כלי איתור. סימוני ההצהרות נלקחו מסריקה טקסטואלית של קובצי מפתח לפי מזהה Git. היקף הבדיקות במדריך הוא המלצה בלבד.
