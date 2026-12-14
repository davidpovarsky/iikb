# Hebrew quote word-boundary regression

Six frozen synthetic tests exercise the current word, outer-quote boundaries,
word ranges, following context, the suggestion bar and real engine typing in
modern, mixed and sacred modes. ASCII and curly internal double quotes have
the same Hebrew acronym meaning as U+05F4. Outer quotes, Latin text, digits
and cross-script joins retain their existing boundaries.

Fixture commit: `d7a863495544cc2451fdb63e5b0b158268323e98`.
Fixture SHA-256: `55acbf00d75baf213ba2601877f62ca035007641d4309b911d5a6b0304392a85`.
Original product base: `c10ec6309f6a6694071c29f5cd05f0362f551849`.

`prepare.py <repository> <new-output-directory>` stages unchanged KeyboardCore
and the relevant original tests. It includes HanlinVendorLexiconTests, the
original helper used by HebrewUnifiedFusionTests. The initial stage omitted
that helper and failed compilation before any assertions; the original failure
is retained. Adding that original file does not alter the fixture or product.

The original GitHub `check` workflow also runs these tests through
`scripts/coretest`. A fixture-only baseline is expected to expose the suspected
word-boundary mismatch before a product change. No baseline RED or candidate
PASS is claimed by this preparation document.

No model, dictionary, score, private keyboard text, confirmation fixture or
release gate is changed. The independent 60-case sample and HebDB bucket 1
remain closed.
