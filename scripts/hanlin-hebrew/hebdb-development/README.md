# HebDB/Tatoeba experiment: not adopted

The frozen model did not produce a consistent cold-prediction improvement. It remains a research artifact. The application's modern, mixed and sacred model resources, scoring weights and defaults are unchanged. The independent keyboard 60 and HebDB bucket 1 remain closed.

## Paired native results

All six runs used the same original KeyboardCore, KenLM and SymSpell implementations and the same native executable. Only the modern KenLM model and its continuation index were replaced in the candidate invocation.

| Development set | Mode | Cold top 3, baseline → candidate | Candidate-pool hits, baseline → candidate |
| --- | --- | --- | --- |
| Legacy modern 70 | modern | 5 → 5 / 70 | 19 → 19 / 70 |
| Legacy modern 70 | mixed | 7 → 7 / 70 | 22 → 22 / 70 |
| Public modern 500 | modern | 116 → 123 / 500 | 233 → 231 / 500 |
| Public modern 500 | mixed | 117 → 118 / 500 | 246 → 245 / 500 |
| Episode-separated HebDB 500 | modern | 75 → 76 / 500 | 188 → 199 / 500 |
| Episode-separated HebDB 500 | mixed | 61 → 59 / 500 | 212 → 222 / 500 |
| Torah 35 control | mixed | 6 → 5 / 35 | 12 → 12 / 35 |
| Torah 35 control | sacred | 5 → 5 / 35 | 10 → 10 / 35 |

The old baseline count vector reproduced exactly: modern 70 gives 5 top-three hits and 19 pool hits; public 500 gives 116 and 233. On HebDB 500, strict modern gained two cold successes and lost one. Mixed gained two and lost four. Pool retrieval improved, but almost all additional pool hits remained outside the three visible predictions. These counts do not justify a default change.

The public-500 increase is development evidence only. Independent audit found 137 complete-context-plus-target and 139 effective-last-four-plus-target overlaps with candidate training. The legacy 70 has three such overlaps. Cases were not filtered after seeing predictions.

## Completion, learning and protection controls

On HebDB 500, two-letter manual completion improved from 188 to 191 among 405 eligible cases in modern mode, and from 191 to 194 in mixed mode. Three-letter completion was 184 → 184 among 305 eligible cases in modern mode and 180 → 181 in mixed mode. Legacy-modern three-letter completion was 36 → 38 among 55 eligible cases. The literal slot was preserved in every run.

Expected eligible KenLM proposals were all collected: kenlm_missing remained zero. The weak-learning leakage counter remained zero. Automatic-change counts were unchanged: zero on the legacy 117 controls, one per mode on public 500, and two per mode on HebDB 500. Those existing automatic changes are not presented as zero errors or as a device-level protection guarantee.

Learning effects were not uniformly positive. Legacy-modern after-one learning changed 70 → 69 while after-two remained 70. The synthetic mixed learning control changed 11 → 10 after one observation; all 12 appeared after two. These regressions further support retaining the original model.

## Size and host cost

The candidate model plus proposal index totals 3,908,799 bytes, compared with 13,006,825 bytes for the original pair: 9,098,026 fewer bytes. The candidate has 18,738 continuation contexts. This size reduction is useful research evidence, not a substitute for prediction quality.

For the HebDB 500 pair, sampled process-tree peak RSS was 141,934,592 → 134,987,776 bytes. Modern host p95 cold prediction was approximately 0.750 → 0.731 ms; mixed was 10.967 → 11.057 ms. These measurements are from a shared Mac host, in fixed baseline-then-candidate order. They are not keyboard-extension latency, startup, jetsam, physical-device acceptance or Apple QuickType results.

## Frozen inputs and separation

The source consists of 29 pinned, partial text-column extracts from the DK_pre, GK_pre, OH_pre and YO_pre configurations of HebDB. No audio was requested or decoded. The publisher revision is cb51d1ccacba7cb1b85483f29495cfc824a71148; Parquet revision is 49e47eb61242e192f3a1b98878cba449f9e78b88.

Original text was used with the frozen score cutoff 0.3. normalized_text was excluded because it folds final Hebrew letters. Complete episodes were split by source + raw.fname hash. Buckets 0 and 1 were excluded from training; bucket 1 was not tokenized or evaluated.

Training contained 113,004 unique sentences: 381,237 HebDB tokens and 379,772 Tatoeba tokens, selected without repetition using the frozen approximately equal-token-mass rule. Every training row's eligible source was independently verified. The selected development set contains 500 cases from 30 episodes; training uses 246 different episodes. Candidate training contains no selected development complete-context-plus-target or effective-last-four-plus-target sequence. The existing product baseline was not retrained or rewritten.

This development set has weak ASR transcript labels and comes from a partial public podcast sample. It is not a representative keyboard acceptance set. No private typing data or DictaLM training was used.

The exact preparation, audit and benchmark are in ../hebdb-experiment/. Training recipe commit: db7366bcebd018487c984b624a8283e67c512a8e. Benchmark/audit freeze: d75ae17fd1ca1dc8790346220dff69824a3074a3.

## Runtime identity and checks

Native environment: macOS 27.2.1, Xcode 27.2 build 27B52, Swift 6.4.2, arm64. All 241 package source inputs remained unchanged. The selected original synthetic guard suite passed 57 tests in 10 suites.

The 7,145,008-byte benchmark executable has SHA-256 044212a37b723c14f818233eacd3b65508b9147e43b7fd652951d388569495af. The candidate model is 2fbc44bffe23dd313f1b4baca24cd4338978386601f68d5e91b61185176f1fab; its proposal index is 185b2f0852014b5378de9d8c5305165f7410c20ee571fa7873e12d1208058991. All 14 original resource files and all input files were hash-verified before and after measurement.

Build job job_7b72fe0f11a9 ran 21:06:48–21:07:59 UTC. It stayed within the 2 GiB process-tree RAM / 256 MiB package budget. Independent observations found all 57 recorded build PIDs absent. Benchmark job job_f9e6ba5c81c5 ran 21:09:29–21:10:11 UTC, all six invocations exit 0. Independent 21:13:20 observations found all 12 recorded benchmark PIDs absent. There is no continuing native reservation.

## Linux attempt and evidence

A bounded build-only Linux CI attempt used the original swift:6.4.0-noble image and no model or transcript inputs:
https://github.com/davidpovarsky/iikb/actions/runs/49391434431 .

It failed before tests or measurement because the original SymSpellSwift source uses URL.lines and Foundation word enumeration absent from swift-corelibs-foundation. No provider, assertion or tokenizer was replaced to make it pass. The original failed artifact and job status are preserved among the receipts.

The receipts contain aggregate results, exact source/input inventories, native logs for synthetic checks, split audit, training manifests, resource admissions, physical closures and the Linux failure. All 47 compressed receipts pass the original byte/SHA/gzip verifier. Full text-bearing inference output and the native binary remain in owned research staging:

- GCP: /mnt/development/projects/niv-shani-language-e7c1ae98/build/hebdb-model-v1/native-results
- Mac: /Users/m1/builds/niv-shani-language-e7c1ae98/evidence/hebdb-v1
- Full native collection SHA-256: 356ef9c933580335a3c17367ddcb9310a52579adc3203263f63f9ae3eefbc7a7

The source license is preserved verbatim in ../hebdb-experiment/HebDB-LICENSE.txt: CC BY 4.0 with the publisher's additional AI-training-only and voice/likeness restrictions. Code, source text and derived artifacts are distinguished explicitly. Derived model/text files are not committed or added to the app.

Next work concerns a general, measured ranking hypothesis and synthetic source-contract gaps. This model will not be silently adopted or tuned against the closed sets.
