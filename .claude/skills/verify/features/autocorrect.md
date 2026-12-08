# Autocorrect and the suggestion bar

## Sub-features

Correcting on space, backspace offering the original back, tapping a suggestion, joins across a mistyped space ("a out" → "about", "jo." → "job"), text replacements, real words left alone, learning your touches.

## How to get to it (user POV)

Turn on Auto-Correction (iikb app › Settings › Keyboard › Typing; it starts off), then type a misspelled word and press space; the bar above the keys shows the literal word in quotes, the correction in a pill, and a candidate.

## Tests

`AutocorrectTests` and `TypingModelTests` (`scripts/coretest`) pin correcting on space, the revert after delete, tapping the literal or a candidate, and text replacements; accuracy is measured by `scripts/eval` (here on Linux) against `scripts/eval.expected`. `ExtensionTests` (`scripts/verify`) checks that iOS's own text replacements and the app's Auto-Correction switch reach the keyboard, and that the bar draws again after the app comes back from the background.

## Gotchas

In the simulator, coordinate taps on the bar reach the extension only near each word's center, so UI tests tap the suggestion elements, not coordinates.
