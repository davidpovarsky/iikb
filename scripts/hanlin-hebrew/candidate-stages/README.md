# Cold candidate-stage audit

This read-only diagnosis uses the previously published **modern / modern development70** receipt, SHA-256 `d075605ff9d90bf8792205ec46790e99b3e0c8759e19e21993853505690e564c`. It is distinct from the historical 6/60 result and from the unopened independent confirmation sample. It changes no product source, corpus, model, ranking weight or candidate quota.

## Finding

The diagnostic reader reproduces **all 70 original native candidate-presence decisions**, including exactly 19 pool hits and 5 top-three hits.

| Stage reached | Cases |
| --- | ---: |
| Target appears in the native top three | 5 |
| Target is in the candidate pool but falls below the top three | 14 |
| Target is absent from the pool; KenLM has only unigram evidence for these contexts | 41 |
| Target is absent from the pool; its contextual n-gram falls below the packed twelve-proposal boundary | 10 |
| Missing target vocabulary, dictionary/mode rejection or additional runtime truncation | 0 |

Every target is present in the modern lexicon, shared lexicon and original KenLM vocabulary. Target contributions before merging are lexical 6, original corpus 14, additional corpus 9 and KenLM 7; these overlap.

There are 13 contexts with a full matching model n-gram that is absent from the KenLM proposal index. Three still reach the pool through another source. All 13 index rows contain twelve proposals. The original query engine scored all 156 retained proposals in their exact contexts: none has a lower quantized model probability than the omitted target. Thus the ten remaining misses are consistent with the existing packed-index limit, rather than a newly established collection defect.

The entire modern proposal index has 84,534 rows, each containing at most twelve words. Increasing the runtime request limit would not recover a thirteenth packed proposal. Its 15,849 unique terms and all context keys already use the canonical normalization; there is no recovered term from moving normalization before shared-dictionary validation.

LatinIME and SymSpell serve typed-word correction paths. They are not next-word generators cut off by an earlier provider in this measurement. Strict mode intentionally disables the old mixed-domain neural network. The selected domain lexicon is already chosen in `Corrector.init`; the previously withdrawn domain-before-quota hypothesis remains withdrawn.

## Decision

The measured limitation is sparse contextual evidence in the existing model and its bounded proposal index, plus ranking for the fourteen targets already present. This audit does not establish a source bug that justifies expanding a quota or changing weights. It does not support another training experiment on the same answers. Cold-quality acceptance remains open.

## Method

`diagnose.py` admits only the exact reference hash above. Its HXL2 trie, priority heap, HXC lookup and candidate eligibility readers follow the existing source. For these frozen contexts (Hebrew letters and spaces, including two empty contexts), its context-key construction matches the native path. Every resulting target-presence flag is asserted against the original native output.

The original KenLM `query` executable was compiled from the already restored source at revision `4cb443e60b7bf2c0ddf3c745378f76cb59e254e5`, using the existing build cache. This took 3.54 seconds, with maximum child RSS 110,088 KiB. No model was trained or downloaded. Query binary SHA-256 is `798e55ef5f882c9d3b623c26bab9bd4a51dc22536e2e61a4a0166ec2e8b97fd0`; the bundled model remains `36f05a7b422f7aa3ec4ba5811ef7ca6482bf2bc9ad2869a7c3fc72d827c24cbb`.

The tool queries the target unigram and each context suffix, retaining vocabulary IDs, matched n-gram length and log probability. It would reset context after unknown words like the app adapter; this input required zero resets. Additional queries compare the retained index words at each omitted full n-gram boundary. Raw inputs, outputs, execution receipts and source/resource hashes are preserved.

Two diagnostic setup failures are retained: the first launcher referenced an unavailable `/usr/bin/time`, before any compilation; the first output parser requested word verbosity without sentence separators. The correction requested the original query's sentence verbosity as well. All input-line and token assertions remain. These are diagnostic setup failures, not product failures.

## Reproduction

From a checkout containing the existing bundled resources and a matching original KenLM query binary:

```sh
python3 scripts/hanlin-hebrew/candidate-stages/diagnose.py \\
  --root /absolute/path/to/checkout \\
  --query /absolute/path/to/original/kenlm/query \\
  --output /new/owned/output-directory
```

The output directory must be new. The program emits an aggregate report and row identities without printing target words; the retained raw native input is the already published synthetic development data. The final audit is `audit-v3`; earlier stages are retained separately.

All receipt payloads are byte-preserving gzip files with compressed and original byte counts and SHA-256 values in `receipts/INDEX.json`. Verify them using:

```sh
python3 scripts/hanlin-hebrew/context-development/verify_receipts.py \\
  scripts/hanlin-hebrew/candidate-stages/receipts
```

The original model, resource provenance and component licenses continue to apply. No model or corpus is included in this evidence directory.
