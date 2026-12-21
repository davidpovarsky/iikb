# Typing

## Sub-features

Autocapitalization (off until you turn it on in Settings › Keyboard › Typing), double-space period, shift and double-tap caps lock, holding shift, `123` and `#+=` layers, sliding from a layer key to type one symbol and come back, delete and its speed-up to words, return, the space bar trackpad (along a line and up and down lines), long-press accents, iPad flick-down secondaries, smart punctuation, the one-handed keyboard (hold 123, the chevron), the 123 menu (hold 123: left, both and right hands in one row, the current one above the key, then Split on the open Duo held wide, Next Keyboard where iOS asks for one, and iikb Settings).

## How to get to it (user POV)

Open the iikb app, tap the text field, and iikb is the keyboard.

## Tests

What each `KeyboardEvent` does is pinned in `TypingEngineTests`, `TypingDetailsTests`, `OneHandedTests`, `LinesTests` and `TrackpadDragTests` (`scripts/coretest`); what a touch on the keys sends (a hold's accents or digit, a tap that wanders, a flick on an iPad's key, the space bar's trackpad, sliding from delete, the emoji key's hold) in `KeyboardViewTouchTests`, and delete's speed-up in `holdingDeleteSpeedsUpToWholeWordsAfterTwentyCharacters` (KeyboardUITests, `scripts/ci scripts/test`). `-iikbOneHanded left|right|off` sets the hand at launch for screenshots; `scripts/ci 'CAPTURE=menu scripts/capture'` grabs frames of the open menu.
