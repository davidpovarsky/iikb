# Hebrew context development measurement

This directory contains a development-only evaluator using the existing production Hebrew resources and the original native KenLM and SymSpell implementations. It does not load UIKit, LatinIME, Apple QuickType, or a physical keyboard extension. No model training or engine replacement is performed.

## Inputs and meaning

The existing modern and mixed continuous development fixtures contribute 70 word targets, reported as `modern`. The Torah development fixture contributes 35. The additional 12 `learning` rows are newly declared synthetic out-of-dictionary words for testing one-observation behavior. They are not a general-language test set. Each row starts with empty memory; the warm measurements record that row’s target once and twice through the public `Corrector.record` API.

No frozen 60-case sample, held-out calibration file, or sealed confirmation archive is opened. Input and production-resource hashes are in the manifests.

## Single-observation change

A real observation may now contribute a weak manual next-word suggestion in its observed Hebrew register. The existing next-word path already requested single observations and scored them with weight 0.25; strict-domain eligibility discarded those proposals before scoring. The change admits only that observed personal source on an empty-prefix next-word request. Prefix suggestions, unrelated contexts, other strict domains, and automatic edits keep their separate guards.

Removing explicit keep does not erase recorded usage, so the weak contextual next word remains available; prefix authority is removed. Forgetting usage removes the weak next word. This is an intentional product behavior change. The original full suite recorded four failures in the old before-keep/after-stop-keep next-word expectations; those receipts are preserved. The replacement test keeps the prefix, domain, usage-forgetting, and no-automatic-edit checks.

## Actual paired native measurements

Baseline Core is `773acd47778b6160740a40f121fb604ee56dd57c`; candidate product change is `27f86c169709a70b71cb4345243aa8ec9e8d69a0`. Native measurement used harness head `246db142b32d9b43eec187ac4b2972ed4f928744`, whose product tree is unchanged from the candidate. The keep-contract test update is `eaa635a1db44e63e44f2b6e88b19accd51c8251f`.

| Development rows / mode | Count | Cold top3 before → after | After one record before → after | After two records before → after |
|---|---:|---:|---:|---:|
| learning/modern | 12 | 0 → 0 | 0 → 12 | 12 → 12 |
| modern/modern | 70 | 5 → 5 | 70 → 70 | 70 → 70 |
| learning/mixed | 12 | 0 → 0 | 11 → 11 | 12 → 12 |
| modern/mixed | 70 | 7 → 7 | 49 → 49 | 70 → 70 |
| torah/mixed | 35 | 6 → 6 | 27 → 27 | 35 → 35 |
| learning/sacred | 12 | 0 → 0 | 0 → 12 | 12 → 12 |
| torah/sacred | 35 | 5 → 5 | 34 → 35 | 35 → 35 |

Weak-prefix leakage and automatic changes are zero in every measured row on both sides. Cold accuracy is unchanged. The gain on the 12 synthetic words demonstrates contextual learning behavior; it does not establish broad modern-Hebrew quality or Apple parity.

## Actual mixed KenLM collection measurement

Baseline Core is eaa635a1; candidate product is 0bb9ca11, measured with exact Core/harness ade55111. The original MixedKenLM provider interleaves two bounded twelve-word streams. The caller's old twelve-item request cut that union before shared scoring. Mixed mode now requests 24; strict modes continue to request 12. Existing validity, prefix, domain, manual-only and scoring rules are unchanged.

Across the 117 declared mixed-mode development requests, 1,864 distinct eligible KenLM proposal occurrences were expected (one word per request after context-key deduplication). The old collection dropped 662; the new collection dropped 0. The retained actual-provider witness contains distinct eligible proposals beyond rank 6 from each original domain stream.

| Development rows / mixed mode | Requests | Expected proposals | Missing before | Missing after | Cold top3 before → after |
|---|---:|---:|---:|---:|---:|
| learning | 12 | 133 | 48 | 0 | 0 → 0 |
| modern | 70 | 1,078 | 381 | 0 | 7 → 7 |
| torah | 35 | 653 | 233 | 0 | 6 → 6 |

All strict-mode rows are identical. Every measured cold, once-learned and twice-learned top3 total is unchanged; this is a source-collection correctness gain, not a demonstrated top3 gain. Automatic changes and weak-prefix learning remain 0 in all rows and are explicit comparison guards. Native focused validation passed 29 tests in 5 suites. The job completed in 211.84s, sampled peak RSS 1,686,700,032B and maximum incremental disk 2,150,400B; owned PID/group 51233 was absent at the independent return check. No Apple or installed-device comparison is inferred.

The original pool manifest is preserved byte-for-byte. A clarified manifest separates inherited historical learning fields from this pair's exact source, binary, test and resource provenance.

## Validation provenance

- Linux run `49183288149` failed before tests because the original SymSpellSwift implementation uses Darwin Foundation APIs. The vendor implementation was preserved.
- Native CI run `49183492560` remained queued on `xcode-27` and was cancelled before direct Mac execution.
- Direct Mac attempts preserved the native harness type error, test tuple-label compile error, and omitted-resource fixture crash. Exact shipped source/resource fixtures were then restored.
- The baseline behavioral regression compiles and produces the expected six failures: prediction, snapshot and restored memory in modern and sacred modes.
- Candidate full Core at the original keep contract completed 765 tests in 90 suites with the four documented expectation failures. The updated-contract full gate stopped at its finite deadline without a complete summary; it is not a full-suite PASS. The retained compiled eaa test bundle was then used for the finite changed-contract gate: four tests in two suites, nine parameter cases, passed. The exact log and acceptance/resource receipts are included here. The fast targeted run completed between resource samples; a sampled maximum RSS of zero is not a claim of zero memory use.

The source and receipts remain in isolated workspaces on GCP and Mac 1. The unavailable temporary diagnostic workflow was removed from the final tree; the failed and cancelled run IDs remain documented. Original failure logs are retained as gzip files, with compressed and original content hashes in INDEX.json. The mixed-pool collection experiment is measured separately from these learning results. A later strict-domain collection hypothesis was rejected in source review: Corrector initialization already selects the domain lexicon for weighted strict modes. Its redundant product/test/measurement additions in 6ea462a7 were removed in a new commit before any native domain job. No baseline failure, improvement, or acceptance is claimed for that hypothesis.

## Running

Use an admitted macOS host with the original vendor-compatible Swift toolchain and all tracked source/resource files. `python3 scripts/hanlin-hebrew/context-development/run.py` creates a new paired output directory and refuses to overwrite previous evidence. It builds a standalone native package, records expected baseline behavior, tests the focused candidate contract and measures the declared development inputs. The default learning comparison pins Core 773acd47 against eaa635a1; --pool pins eaa635a1 against 0bb9ca11. Later harness changes therefore do not silently mix product deltas. The learning and mixed-collection measurements keep their own receipts. The full historical Core run is reported separately and is not repeated by these experiment commands. For an existing owned build, explicit phase-resume receipts preserve failed logs and record source equivalence before reusing compilation outputs.

Host measurements and Core tests do not replace installed application, physical keyboard, RTL, clipboard, dictation, or matched Apple acceptance.
