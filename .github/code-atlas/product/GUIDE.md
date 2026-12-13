# Niv · מקלדת וקול

[חזרה למפת המאגר](../../../CODE_ATLAS.md) · [תיקיות מימוש](MODULES.md) · [עץ מלא](TREE.txt) · [מפתח נתיבים](paths.tsv) · [הצהרות נבחרות](symbols.tsv)

**davidpovarsky/iikb** · [עץ הגרסה](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/) · 1,504 נתיבים

`release/niv-unified-b27-20261211` · `b8c8b985ebc6337c0f2cd4a51798f8535be1669a`

מקור ההשוואה — [AVGVSTVS96/iikb](https://github.com/AVGVSTVS96/iikb/tree/b566de0576360f238d3ee7aaf08c98b1641b8897) · b566de0576360f238d3ee7aaf08c98b1641b8897

## משימה לדוגמה · שינוי אופן הצגת מקש עברי

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| כללי המקלדת | [`Packages/KeyboardModules/Sources/KeyboardCore`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardCore) | [`Packages/KeyboardModules/Sources/KeyboardCore/Keys/Key.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardCore/Keys/Key.swift) [Key](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardCore/Keys/Key.swift#L47) | נתיב משותף שהשתנה |
| רכיבי התצוגה | [`Packages/KeyboardModules/Sources/KeyboardUI`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardUI) | [`Packages/KeyboardModules/Sources/KeyboardUI/KeyView.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardUI/KeyView.swift) [KeyView](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardUI/KeyView.swift#L4) | נתיב משותף שהשתנה |
| הרכבה | [`Packages/KeyboardModules/Sources/FullKeyboard`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/FullKeyboard) | [`Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift) [Chats](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift#L11) | נתיב משותף שהשתנה |
| בדיקות מודולים | [`Packages/KeyboardModules/Tests`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests) | [`Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift) [GifTests](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift#L7) | זהה למקור |

הפרידו משמעות מקש מצורתו. בדקו שינוי שפה, עברית עם ספרות ומקלדת צרה. הימנעו משינוי Vendor.

## איפה משלבים שינוי

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| מצב ואחסון | [`Packages/KeyboardModules/Sources/KeyboardStore`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardStore) | [`Packages/KeyboardModules/Sources/KeyboardStore/MemoryStore.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardStore/MemoryStore.swift) [MemoryStore](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardStore/MemoryStore.swift#L13) | נתיב משותף שהשתנה |
| בחירה בין מצבים | [`Packages/KeyboardModules/Sources/KeyboardArbiter`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardArbiter) | [`Packages/KeyboardModules/Sources/KeyboardArbiter/include/KeyboardArbiter.h`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardArbiter/include/KeyboardArbiter.h)  | זהה למקור |
| הגדרות מארח | [`App/Settings`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings) | [`App/Settings/SettingsPage.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings/SettingsPage.swift) [SettingsPage](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings/SettingsPage.swift#L9) | נתיב משותף שהשתנה |
| קול | [`Packages/Voice`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice) | [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice/Package.swift)  | נתיב משותף שהשתנה |
| לקוח Android | [`android/app`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/android/app) | [`android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt) [Iikb](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/android/app/src/main/kotlin/com/shahidy/iikb/Iikb.kt#L6) | זהה למקור |

הטבלה מתארת סדר בדיקה מומלץ. הדוגמאות בתיקיות הן נקודות עיון. התאימו את השינוי למחלקה או לממשק הקיימים לאחר בדיקת הקריאות והבעלות.

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים. קראו את הוראות המאגר והוראות התיקיות החלות על הקובץ. [`AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/AGENTS.md) · [`App/AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/AGENTS.md) · [`android/AGENTS.md`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/android/AGENTS.md)
2. השוו את שורות היעד למקור ולהיסטוריה. שמרו את קוד המקור ואת החוזים הקיימים. הרחבה מקומית שייכת לשכבת הפורק. נתיב חדש או שונה אינו הוכחת בעלות.
3. ודאו שהקובץ נכלל ביעד, בחבילה או ברישום הנכון. [`package.json`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/package.json) · [`Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Package.swift) · [`web/Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/web/Package.swift) · [`android/Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/android/Package.swift) · [`simulators/package.json`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/simulators/package.json) · [`web/site/package.json`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/web/site/package.json) · [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice/Package.swift)
4. התחילו בבדיקה הקרובה לפעולה, שחזרו את המקרה המקורי והוסיפו מקרה גבול. [`Packages/KeyboardModules/Tests`](https://github.com/davidpovarsky/iikb/tree/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests) · [`server/backup.test.ts`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/server/backup.test.ts) · [`sources/record.test.ts`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/sources/record.test.ts) · [`UITests/BackTests.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/UITests/BackTests.swift) · [`UITests/ChatTests.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/UITests/ChatTests.swift)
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
  App/  (77)
  Config/  (4)
  Controls/  (5)
  Keyboard/  (4)
  Package.swift
  Packages/  (770)
  TestFlight/  (2)
  Tools/  (10)
  UITests/  (37)
  android/  (130)
  brand/  (69)
  ci_scripts/  (3)
  copy/  (3)
  docs/  (16)
  extensions/  (2)
  mac/  (1)
  package.json
  scripts/  (240)
  server/  (3)
  shots/  (3)
  simulators/  (2)
  sources/  (2)
  web/  (75)
```

## אינדקס לפי שמות ונתיבים

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| בנייה וכלים | 261 | [`Packages/Voice/Package.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice/Package.swift) · [`bun.lock`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/bun.lock) |
| מימוש נוסף | 293 | [`App/Settings/TypingLogBox.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings/TypingLogBox.swift) · [`Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/FullKeyboard/Chats.swift) |
| מסכים ותצוגה | 64 | [`App/Settings/SettingsPage.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings/SettingsPage.swift) · [`App/Settings/ChangelogPage.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/App/Settings/ChangelogPage.swift) |
| רכיבי ממשק | 39 | [`Controls/MicControl.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Controls/MicControl.swift) · [`web/demo/style.css`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/web/demo/style.css) |
| מצב ובקרים | 12 | [`Packages/KeyboardModules/Sources/KeyboardStore/MemoryStore.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardStore/MemoryStore.swift) · [`Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Sources/KeyboardStore/SnippetStore.swift) |
| שירותים וגישור | 10 | [`server/backup.ts`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/server/backup.ts) · [`server/keystroke.ts`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/server/keystroke.ts) |
| מודלים וחוזים | 8 | [`Packages/Voice/Sources/VoiceModels/CleanModel.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice/Sources/VoiceModels/CleanModel.swift) · [`Packages/Voice/Sources/VoiceModels/VoiceModel.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/Voice/Sources/VoiceModels/VoiceModel.swift) |
| בדיקות | 177 | [`Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests/KeyboardUITests/GifTests.swift) · [`Packages/KeyboardModules/Tests/KeyboardCoreTests/GateTests.swift`](https://github.com/davidpovarsky/iikb/blob/b8c8b985ebc6337c0f2cd4a51798f8535be1669a/Packages/KeyboardModules/Tests/KeyboardCoreTests/GateTests.swift) |

העץ משקף את גרסת המקור שלפני הוספת המדריך. הסיווג האוטומטי הוא כלי איתור. סימוני ההצהרות נלקחו מסריקה טקסטואלית של קובצי מפתח לפי מזהה Git. היקף הבדיקות במדריך הוא המלצה בלבד.
