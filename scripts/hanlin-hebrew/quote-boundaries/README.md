# Hebrew quote word boundaries

Internal ASCII and curly double quotes now remain part of a Hebrew word when
they sit between Hebrew letters. This lets the current word, word ranges,
suggestion bar, completions, typing and following context use the whole acronym.
The global character classifier and existing quote normalization are unchanged.

The narrow source change is in `KeyboardCore/Typing/Words.swift`, source commit
`674a4195f6141124a855a6ff83934cbcf5dc3664`. It adds a Hebrew-neighbor predicate to
the existing range scan and backward current-word scan. It does not change
models, dictionaries, fusion, score weights, learning storage, providers or UI.

## Frozen comparison

Product base: `c10ec6309f6a6694071c29f5cd05f0362f551849`.
Fixture commit: `d7a863495544cc2451fdb63e5b0b158268323e98`.
Fixture SHA-256: `55acbf00d75baf213ba2601877f62ca035007641d4309b911d5a6b0304392a85`.
The same 127-line fixture was used before and after the change.

| Gate | Original baseline | Candidate |
| --- | --- | --- |
| Native macOS Core, 72 tests / 11 suites | 96 issues in five new test methods | 72 tests passed; no issues |
| Original GitHub Core, 791 tests / 94 suites | The same 96 issues in the same five methods | 791 tests passed; no issues |
| Original GitHub TypeScript gate | Passed | Passed |
| Native source-format check | Original source | Passed, original configuration |
| Input integrity | 114 files, unchanged during run | Same fixture and controls; only Words.swift changed |

The six new methods cover current-word extraction, word ranges, following
context, the suggestion bar and completion, actual engine typing, and unchanged
outer-quote/non-Hebrew boundaries. ASCII double quote, both curly double quotes
and Hebrew gershayim are exercised, with a niqqud-bearing stem and all three
Hebrew modes. English apostrophes, Latin text, digits and cross-script joins
remain controls. A closing quote or an unfinished prefix ending in a quote is
not newly classified as an internal quote; extending incomplete quoted prefixes
is outside this change.

The native baseline had 3 range issues, 12 current-word issues, 45 context
issues, 18 bar/completion issues and 18 actual-typing issues. All existing
tests and the new outer-quote controls passed. Full CI baseline
[49403005906](https://github.com/davidpovarsky/iikb/actions/runs/49403005906)
completed before the candidate was pushed. Candidate
[49405407130](https://github.com/davidpovarsky/iikb/actions/runs/49405407130)
passed both jobs on source delivery 8db14ab5; its original Core suite passed
791 tests in 94 suites at 22:15:03 UTC. Both full raw logs are retained.

## Native execution

The original command on both sides was:

```sh
xcrun swift test -c release -Xswiftc -enable-testing --jobs 1
```

Mac1 M4 used Xcode 27.2 / Swift 6.4.2 through a local DEVELOPER_DIR. The stage
contained only the original pure KeyboardCore sources and selected original
guards, plus the frozen six-method regression fixture. No simulator, signing,
new provider or replacement implementation was used.

| Execution | Time in UTC, 2026-12-14 | Result |
| --- | --- | --- |
| Baseline 1 | 21:49:32 admission | Not entered: fresh available RAM below the then joined budget |
| Baseline 2 | 21:51:13–21:51:59 | Compile failure before tests: stage omitted an original test helper |
| Baseline 3 | 21:54:17 admission | Not entered: fresh available RAM below the then joined budget |
| Baseline 4 | 22:00:04–22:00:11 | Valid RED: 72 tests / 11 suites, 96 issues |
| Candidate 1 | 22:02:57–22:03:41 | GREEN: 72 tests / 11 suites |
| Candidate physical closure | 22:07:34, two observations | All nine recorded PIDs absent; own active RAM/NEW 0/0 |

The missing baseline-2 helper was `HanlinVendorLexiconTests.swift`, referenced
by the unchanged `HebrewUnifiedFusionTests`. Copying that original file raised
the stage from 113 to 114 inputs and did not change the regression fixture or
product. The compilation failure, RAM refusals and all original logs remain
preserved; they are not counted as product RED or PASS.

Candidate peak descendant RSS was 1,847,525,376 bytes within the declared
2 GiB budget. The observed package size peaked at 113,684,480 bytes, below the
256 MiB ceiling. This build resource observation is not per-keystroke latency
or keyboard-extension memory acceptance.

Native test binaries are retained in the owned evidence workspace:

- Baseline: `c79cdb15432a27e9fa001a03384b0c45272d0118e58ffa82d5feb9a60cc4ffb9`.
- Candidate: `c3d8774640cf53662cce7f3810afb8e8cb975c6215c2be6f0a853bd958d657cc`.

The verified 29-file native collection is 4,096,612 bytes, SHA-256
`2b0c90d6b2641904809a2fecec9aa985e425d73cb4fe0f5a646f0cc5f7782c4f`.
It is retained on Mac1 under
`/Users/m1/builds/niv-shani-language-e7c1ae98/evidence/` and on GCP under
`/mnt/development/projects/niv-shani-language-e7c1ae98/build/quote-boundaries-v1/`.
Public raw receipts are gzip-wrapped without changing their bytes, with
compressed and original sizes/hashes in `receipts/INDEX.json`. The existing
receipt verifier checks the inventory and decompressed data in the original CI.

## Reproduction and scope

`prepare.py <repository> <new-output-directory>` stages unchanged KeyboardCore
and the selected original tests, including the original helper. Run it from the
desired baseline or candidate commit, then use the command above in the stage.
The original `scripts/coretest` runs the full Core suite on CI/Linux.

No private text or learned keyboard data was used. No confirmation set was
opened: the independent 60-case sample and HebDB bucket 1 remain closed.
This is a concrete word-boundary fix, not a claim of improved general cold
prediction quality or parity with Apple's installed keyboard.
