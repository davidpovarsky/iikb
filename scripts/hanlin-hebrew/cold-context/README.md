# Cold modern Hebrew context experiments

This branch preserves two measured development experiments. Neither is an accepted product-quality improvement. Keep the independent owner acceptance sample closed; do not merge the conversational model into the product default based on these results.

## Conditional scoring checkpoint

Commit 6fa4f620d8015ee5437903ae7f38e841c2ac575f exposes conditional probability from the original KenLM query engine and averages it with the existing distribution only for manual next-word suggestions in modern mode, using the calibrated policy with no personal evidence in the current context. An unknown target has zero mass; unavailable context preserves the existing path. Prefix suggestions, automatic corrections, observed contexts, mixed/sacred modes and fallback policies keep the prior scoring route.

The first prototype treated an unknown target as unavailable and allowed it to bypass the mixture scale. That rejected patch and its raw receipts remain in this directory. The corrected checkpoint improved the continuous synthetic development result from 5 to 6 of 70 cold top-three hits, with candidate coverage still 19/70. On the additional original public development set, its resource ablation scored 114/500 against the baseline's 116/500. It is not a consistent quality improvement on its own.

## Conversational model experiment

The original public Tatoeba export and the original training-only Knesset sample were restored through the established archive route, with exact source hashes. No private typing, confirmation samples or DictaLM training were used.

The fixed recipe uses each Tatoeba training sentence once and a deterministic sample of Knesset training sentences with approximately equal token mass. It retains the exact original normalized-sentence partition: blake2b with person niv-context-v3, modulo 20, excluding buckets 0 and 1. Duplicate normalized sentences are excluded across the sources. The balanced corpus contains 191,134 Tatoeba sentences / 956,593 tokens and 256,851 Knesset sentences / 958,980 tokens. Tatoeba counts reproduce the existing corpus provenance exactly.

Training corpus SHA-256: cfd597fc7a62bed11da59c17eebf27c11b1590e7cd75b4db1fc6a5820b32696a.

Original KenLM revision 4cb443e60b7bf2c0ddf3c745378f76cb59e254e5 was built using the original archived dependency packages in a local prefix. The model uses the existing five-gram modified Kneser-Ney recipe, prune 0 1 2 3 4, and quantized trie options -q 8 -b 8 -a 64. No upstream implementation or global dependency installation was changed.

The new model is 5,448,091 bytes; its HXC1 continuation index is 1,743,148 bytes with 47,141 context rows, capped at 12 continuations per row. These are rows in the new index, not 47,141 contexts absent from all previous resources. The original models, indices, corpus resources and source histories remain present.

The experimental native adapter unions the new and original proposals in a bounded cold next-word path. Its original continuation and lift methods remain unchanged. Modern mode alone loads the additional model. The new path abstains after personal evidence appears in the current context; prefix, automatic correction, mixed and sacred behavior remains on the original path. Candidates still require existing word and register validation.

Tatoeba contributors and CC BY 2.0 FR attribution remain in he-tatoeba-attribution.txt. The source Knesset transcription remains CC0-1.0. KenLM's LGPL and component notices remain unchanged. All existing Dicta restrictions continue to apply to their original resources.

## Results

Baseline: merge 926e02135e2255ac704b07f4f3036c3f736e12e6, retaining PR 10 and PR 11. Native runtime: M4 Mac, Xcode 27.2, Swift 6.4.2. Both resource ablations use the same conversational-experiment binary.

| Development set / measure | Baseline | Scoring only | Conversational model |
| --- | ---: | ---: | ---: |
| Continuous modern cold top 3 | 5/70 | 6/70 | 5/70 |
| Continuous modern candidate coverage | 19/70 | 19/70 | 19/70 |
| Public modern development cold top 3 | 116/500 | 114/500 | 123/500 |
| Public modern development candidate coverage | 233/500 | 233/500 | 234/500 |

The scoring-only continuous output is byte-for-byte identical to the earlier normalized result: SHA-256 4183827bc593836cc6bb8c08ad462731bee74bc5e0811591aa6727be9a1077b5. There is no hidden selection of a better continuous result.

Warm continuous modern results remain 70/70 after one observation; the 12 synthetic learning cases remain 12/12. All mixed/sacred continuous rows, including diagnostics, are exactly equal. Continuous automatic-change and weak-prefix-leak counts remain zero. On the public 500, both sides have the same existing one automatic-change event, 498/500 after one observation and 500/500 after two; mixed cold remains 117/500 and prefix leak remains zero.

The original public development file was restored directly from the verified archive. All 500 cases were verified against original bucket 0, and no training sentence is in bucket 0 or 1. However, 160/500 full prefix-plus-target queries occur in other training sentences; 179/500 overlap the effective last-four-word context plus target. Therefore this is same-corpus development, not independent generalization or confirmation. The evaluation was already launched when the additional audit request arrived; results were not opened until the overlap audit completed. No cases were filtered after seeing a result.

A separate training-support diagnostic explains the continuous pool ceiling: only 30/70 target transitions occur in the balanced training corpus. Twelve targets missing from the pool have training support, but their count ranks are 31–530; none is in a context's top 24. Expanding a small proposal cap or removing a few prune thresholds is not supported as a solution. No development phrases were inserted into training.

## Native safety and cost

The existing six focused Core suites passed 35 tests. Five actual-model tests passed, covering probability bounds, unavailable/OOV context, context reset, original prefix/correction/observed-context equivalence, and bounded new proposals. The new resource demonstrably contributes native proposals; it was not merely loaded beside an unchanged candidate pool.

Ten paired host replays, alternating order after one warmup pair, measured the entire replay including process startup, all modes, cold/warm calls and corrections:

| Measure | Baseline | Conversational experiment |
| --- | ---: | ---: |
| Median complete replay | 1,990.99 ms | 2,003.98 ms |
| p95 complete replay | 2,088.43 ms | 2,067.24 ms |
| Maximum process RSS | 82,935,808 bytes | 97,271,808 bytes |

Both sides produced one stable output hash across repeated runs. These are shared-host process measures, not per-key latency, installed-extension memory or physical iPad jetsam acceptance. The harness loads both the original and cold modern adapters while evaluating all modes, so the increase includes their mapped resources and handles. The marginal development gain does not by itself justify the cost.

The first training attempt stopped before lmplz because /usr/bin/time was absent. The preserved retry changes only resource measurement to Python; it reproduces identical training bytes. Original lmplz reported RSSMax 210,612 KiB and VmPeak 958,136 KiB. The entire restored local builder/training lane remained below its 1 GiB new-disk allocation. The earlier SSH/Python source-encoding failure is also retained; it occurred before native tests and was corrected by ASCII base64 transport.

## Reproduction and review

Native development command in a tracked checkout:

```sh
DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer python3 scripts/hanlin-hebrew/cold-context/run.py --out build/cold-context-development
```

The runner refuses existing output directories, records source/resource/fixture hashes and native logs, and does not read held-out data. Its current package commands were executed manually in the existing isolated native lane; the wrapper itself has not yet been run end to end on a new tracked native checkout. Do not report that wrapper as independently verified.

The train_conversation.py tool requires the exact restored input files and pinned native tools. It checks source hashes and exact original Tatoeba training counts. It builds a new output directory, records tool hashes, keeps all logs and limits each native child to 2 GiB address space. Its manifests and recipe explain the restore/build inputs without copying credentials.

All raw receipts are indexed by byte length and SHA-256. Gzip entries include decompressed length and SHA-256. The product branch's context-development/verify_receipts.py verifies this inventory without reformatting evidence. A full product Core CI run, product app/extension build, matched Apple comparison, physical input and independent acceptance remain separate gates.

The experiment's clear disposition is research preservation, with no product-default merge requested. The next bounded investigation uses the existing, pinned Dicta morphology source to test unambiguous lemma-context backoff on training vocabulary; this does not authorize broad prefix stripping, new word validation or automatic edits.
