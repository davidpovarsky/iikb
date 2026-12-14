# Finite-verb context experiment — v1

This is one opt-in research candidate based on 926e02135e2255ac704b07f4f3036c3f736e12e6.
It does not wire new data into LanguageFiles or change the application's defaults.
Quality acceptance is pending. The independent 60-case confirmation remains closed.

The previous experiments remain on their original branches: 6fa4f620 conditional
KenLM scoring and 222da5de balanced conversation model. This experiment uses the
accepted baseline's KenLM implementation and models, without either scoring change.

## Frozen recipe

prepare_vocabulary.py reads the entire pinned modern HXL2 lexicon plus the fixed
training vocabulary. No development inputs are supplied. Native build-mapping.swift
uses the unchanged morphology-lab/DictaMorphologyIndex.swift on the pinned original
database. All highest-ranked Modern analyses must be finite VERBs and agree on
lemma ID, prefix/function, binyan and tense. Person, gender and number are omitted.
Nonfinite, ambiguous, object-suffixed, artificial, inversive-vav and Aramaic analyses
abstain. The recipe is not expanded after looking at quality results.

Coverage: 480,801 forms; 63,748 unambiguous mapped forms; 19,550 classes.
The native full-vocabulary analysis took 149.8 seconds and peaked at 60,866,560
resident bytes on the new Mac1 M4. This is build-time research, not keyboard latency.

build_contexts.py consumes only that mapping and the fixed balanced training file.
It replaces the final context word with its verb class and keeps up to three earlier
surface words unchanged. Target words remain their original training surface forms.
It uses HXC2 support >=3, up to 24 targets per row, and the original deterministic
frequency selection. Limits are frozen at 24,000 / 55,000 / 30,000 / 30,000 rows
for one through four context words. None of these caps was reached.

The resulting data has 3,090 classes, 16,948 mapped forms, and 11,048 context rows:
363,385 bytes of form mapping plus 1,095,452 bytes of context evidence.
Generated data is kept in the owned local research staging area, not Git or app resources.

## Runtime and guards

HebrewMorphologyContext is a pure KeyboardCore mapped-index adapter. Corrector
accepts it as an optional argument defaulting to nil. Only calibrated, cold modern
manual next-word predictions can consume it; personal context evidence, prefix
completion, automatic correction, mixed mode and sacred mode retain their original
routes. A snapshot preserves the optional adapter.

The existing HXC2 reliability calculation supplies bounded probability mass.
Exact surface context retains its mass; morphology fills only the remaining prior.
All proposals pass the existing active-domain lexicon eligibility filter.
No surface text is changed, learned, logged or transmitted by this adapter.

Six focused semantic guards cover shared inflections, exact earlier words,
ambiguous/invalid input abstention, optional wiring and snapshot, mode/policy scope,
learning precedence, prefix/automatic parity, and active-domain eligibility.
The original 35 scoped Core regressions are also run without weakened assertions.
Source manifests and native binary hashes identify the actual compiled candidate.

## Reproduction

1. Restore the exact original DB to a new owned staging path using the existing
   authorized archive helper. Verify SHA256 375db49f7eb6a59cd3ac8f52fd82a269f3c4bf7d4ffd04faa79ae565ec38cf3a.
2. Reproduce the balanced training file using the recipe in commit 222da5de.
   Its SHA256 must be cfd597fc7a62bed11da59c17eebf27c11b1590e7cd75b4db1fc6a5820b32696a.
   Sentence buckets 0 and 1 are excluded before counting; prior Knesset splitting is retained.
3. Run prepare_vocabulary.py with a new output directory. Compile the original
   DictaMorphologyIndex.swift and build-mapping.swift using the pinned native Swift
   compiler with -O and -lsqlite3. Run the executable with database, vocabulary and
   a new output directory.
4. Run build_contexts.py --mapping <mapping.jsonl> --train <fixed-train.txt>
   --out <new-pack-directory>. Keep its manifest and original source notices.
5. Stage the exact Core, original native engines/vendors, the eight existing scoped
   test helper files plus HebrewMorphologyContextTests.swift, and this main.swift
   as the ContextDevelopment executable. The staged Package.swift and source manifest
   are retained with the actual native evidence.
6. run_staged.py --workspace <owned-native-workspace> --revision <frozen-code-SHA>
   checks every staged file hash before build. It runs the original 70-case
   development matrix and existing public development 500, with fixed input hashes.
   The original baseline binary is checked by SHA and rerun in the same environment.

The public development 500 is not independent generalization: the original audit
found 160 full prefix+target overlaps and 179 effective last-four-context+target
overlaps with other training sentences. No rows are removed after seeing results.
No private keyboard data, reserved confirmation, or DictaLM training is involved.

## Licensing and provenance

The repository's MIT license covers the newly authored recipe/adapter/tests. It does
not relicense the original lookup implementation or its data.

- Original Dicta Wordlist revision: 070dbcf1cfaeeb65fdaef14a6694351dc7570536.
  The existing he-dicta-LICENSE.txt attributes DICTA, The Israel Center for Text
  Analysis, under CC BY-NC 4.0 and links the full terms. That notice is retained.
  The mapping, classes and context artifacts derived using this source must retain
  that provenance and restriction. No commercial-distribution clearance is inferred.
- Tatoeba sentence contributors: existing source export 2026-12-07,
  CC BY 2.0 FR; the complete existing he-tatoeba-attribution.txt remains applicable.
- Knesset transcription source: htext-knesset-plenary
  daf44afc2737942acd57f77ea3299a6bc1b5e2e1, CC0-1.0 per the pinned source manifest.
- Original KenLM and SymSpell notices remain unchanged. This recipe does not retrain
  KenLM or modify upstream vendor implementations.

This is authorized local research. Shipping/default selection requires a separate
quality, memory and existing product-licensing decision; this branch asserts none.
