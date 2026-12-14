# Hebrew quote editing boundaries

This isolated regression follows the accepted internal-quote word scanner.
Product base: 71e3dd7d7fd5175df300be2384c3212392ad4d50; its KeyboardModules tree is
identical to the 791-test CI candidate 8db14ab5.

The existing EditingTests contract says that picking a suggestion while the
caret is inside a word replaces the whole word, including the observed tail.
The current suggested tail scanner still uses the character-only classifier,
and selected words still reject internal ASCII/curly quotes.

Six synthetic methods were frozen before any new product change:
d013c8a955544cba8cb888f95f8ee2853c5e779a, SHA-256
a9de7be494c0cdeb9280dc8ceeedc49ffed76214b1e5629b96a7a2929437ff98.

They cover each interior caret position, a selected acronym, a selected internal
quote with observed Hebrew neighbors, outer quote and cross-script boundaries,
new typing before existing text, and invalid selections. All three Hebrew modes
and ASCII/curly/Hebrew quote spellings participate in the positive controls.
A quote at the end of visible text is not inferred to be internal.

prepare.py stages the unchanged Core, all prior quote guards, the original
EditingTests and the new frozen fixture. No model, corpus, weights, ownership
rules, private text, confirmation60 or HebDB bucket1 is changed or read.
Baseline RED and candidate GREEN are not yet claimed by this preparation.
