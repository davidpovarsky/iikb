# Niv unified Hebrew fusion
Base 9770d8b (KenLM/SymSpell), no Slick. Preserve all pre-existing language assets and original engine source.
- Corrector.hebrewFusionPolicy (.legacy or .unified): local A/B switch, default unified in this candidate. Snapshots retain policy.
- HebrewUnifiedFusion: pool of normalized surface words with independent source/rank evidence. Shared context scorer; no comparison of raw AOSP vs SymSpell integer scores. Exact prefix intent (1–3 characters with >=2 validated matches) preserves completions; for longer/uncertain input, compete in the common rank. Existing explicit substitutions and protected automatic correction decisions retain authority. Known/theoretical valid words remain protected against automatic replacement; manual alternatives are permitted. Domain-specific lexicon gating retained for external words; sacred excludes Apple/LatinIME as before, neural remains mixed-only. Personal histories retained.
- KenLM: direct continuation proposals extracted from exact existing trained ARPA with build_continuations.py. Up to twelve continuations per 1–4 word context, 84,534 modern and 123,344 sacred rows. No retraining or new corpus. HXC1 mapped index; native KenLM still provides contextual lift. Separate provenance hashes.
- Old context list contributes to next-word reciprocal-rank fusion with equal weight instead of fixed 1.5 advantage; learned continuation still bypasses legacy fusion.
- Trace is returned in memory on demand, not persisted, networked, or collected from users. Benchmark uses public synthetic inputs.
- benchmark_fusion.swift measures both legacy/unified on same resources, actual manual bar and prefix ranking, generated typo recall and auto correctness, literal preservation, next-word accuracy, host latency. Ablations: no-kenlm, no-symspell, no-neural, no-legacy, no-expanded-context. Host benchmark uses actual native KenLM/SymSpell but does not invoke UIKit or native LatinIME geometry; those are checked in iOS tests. Same previously frozen corpus is a regression set, not a new independent holdout.
- Keep physical-device acceptance, licensing and release promotion separate from code and simulator tests.

## Measured regression and ablation results

Frozen prior regression targets: 750 modern + 1,198 Torah. Two manual slots on the bar after three letters (not merely the internal prefix ranking); top-three next word; synthetic single-edit typo targets; legacy automatic authority unchanged. No UIKit or AOSP candidate injection in this host test.

|Domain / mode|Manual typo hits legacy → unified|Prefix3 bar legacy → unified|Next3 legacy → unified|
|---|---:|---:|---:|
|modern / modern|191 → 230/274|393 → 395/624|115 → 115/750|
|modern / mixed|239 → 237/274|349 → 348/624|83 → 98/750|
|torah / sacred|209 → 252/344|527 → 528/882|158 → 158/1198|
|torah / mixed|277 → 274/344|450 → 451/882|103 → 119/1198|

No valid-word automatic changes, no literal loss; unchanged synthetic auto-correction hit counts across all four rows. Small mixed-mode manual typo and modern prefix regressions remain; no universal quality superiority claimed. Host measured p95 for the unified full bar 2.44–6.79 ms, variable machine load, not device UI latency. The earlier .legacy path remains as a rollback.

Ablation: fixed 100 targets/domain from development, six configurations (24 domain/mode rows). In strict modern, disabling SymSpell reduces typo bar hits 32/35 to 0/35; strict sacred 18/22 to 1/22. Mixed modern disabling SymSpell changes 30/35 to 32/35. Disabling expanded context reduces modern strict next3 from 18/100 to 6/100. No general conclusion from small samples; host ablation excludes Apple and native LatinIME; synthetic source tests cover simultaneous collection.

## Mixed-mode calibration
Development-only selection among .6, 1.2, 2.0 touch rank bonus weights, constrained to no loss in prefix/next/automatic/literal metrics. Selected 2.0. Exact-prefix intent now uses the original common context ranking instead of spelling bonuses in mixed mode. Manual correction may receive a bounded touch rank bonus; automatic authority unchanged. Strict modes unchanged. The .unified and .legacy policies remain available for deterministic comparisons.

Previously fixed 1,948-target regression: mixed modern manual typo 237→241/274; mixed Torah 274→283/344; prefix3 348→349/624 and 451→451/882. Next3 and automatic commit unchanged, no valid-word automatic changes. Additional 120 manually authored targets frozen before evaluation (calibration-fresh-fixed.json; 60 modern, 60 Torah/Aramaic): identical measured metrics. These tests are host synthetic tests, not general Apple parity or physical device acceptance. Exact selection and source hashes are recorded in calibration-selection.json. No new corpus, no new neural training.
