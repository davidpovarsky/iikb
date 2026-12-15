# Owned Hebrew context for cloud predictions

Product commit: `671c147bc0c9887be304bf64e47d76cd1616fe7b`.

Base: `faeaeb69307f6811ab5aba7f79de562d66abc9a9`.

## Product change

An earlier punctuation-bearing or Latin token previously disabled a cloud plan even after the user continued with a complete Hebrew word. The adapter now takes the final contiguous Hebrew run within text owned by this keyboard. Newlines, tabs and other non-space whitespace end the previous context. A complete owned word after host whitespace is eligible; an owned fragment of a host word is discarded.

The existing eight-word and 160-character limits, short Hebrew prefix, opt-in, modern-only mode, private-field, selection, revision and protected-local-bar checks remain. Cloud responses still affect only the manual suggestion bar. The local corrector, learning, automatic commit, model, ranking weights, credentials and network client are unchanged.

## Native paired result

The final test fixture is identical in both runs. The manifest comparison changes exactly one native source file, `Sources/KeyboardCore/Typing/NivCloudPrediction.swift`.

| Run | Product source | Result |
| --- | --- | --- |
| `baseline-3` | Unchanged base | 13 tests in 2 suites; 17 issues in the new resumption cases |
| `candidate-2` | Product commit above | 13 tests in 2 suites PASS, zero issues |

The five original cloud tests passed in both runs. The new tests cover punctuation and Latin boundaries; newline, tab and nonbreaking-space boundaries; fully owned words after host whitespace; partial host words; unsupported immediate tokens; bounded context; manual-bar-only application; and privacy, opt-out, stale revision and mode changes.

The final baseline completed at 19:05:30 UTC and the candidate at 19:07:08 UTC on 14 December 2026, on the new Mac1 M4, using Xcode 27.2 and one build job. The strict Swift formatter check passed.

The final test source SHA-256 is `09933f05a4b0e19e5d54a6b782f3b93279450f91dc9cce77c4009c9200f36ac3`. Candidate product source SHA-256 is `341abd3b3a44ddd02af20a9dfd67d2aab5b6829283df087bb294b1def67fb009`. The native test binary SHA-256 is `d41faf624ca080bc649959f2f5c5faa4219dfc8d6218589f184fb8d448522d7c`; its actual Swift Build path is recorded in `test-binaries.json.gz`.

## Earlier fixture failures are retained

The first baseline did not compile because a new Swift Testing macro wrapped a mutating method directly. The test was corrected to evaluate the mutation before asserting its Boolean result.

The first candidate passed the context cases but exposed an incorrect new expectation about fusion order. The unchanged reciprocal-rank fusion retains the strongest local word ahead of the lower-scored second remote word. Only that exact expected word was corrected; the ranking implementation and weights were not edited. The final paired run repeated the baseline and candidate with the same corrected fixture and retained all assertions.

These earlier logs and manifests are included alongside the final pair. A compile failure is not counted as a product regression, and the intermediate candidate is not presented as passing.

## Scope and reproduction

This is an adapter regression result, not a cold-prediction accuracy improvement, Apple comparison, live-service test, App Attest test or device acceptance. Every typed string is synthetic. No private text, held-out quality input, live cloud request or model execution was used.

The standalone package contains the original KeyboardCore source and three test files: `TestDocument.swift`, `NivCloudPredictionTests.swift` and `NivCloudOwnedContextTests.swift`. Its `Package.swift` is preserved in the receipts. In a new owned staging directory, reconstruct those files from the product commit and run:

```sh
DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer \
  xcrun swift test -c release -Xswiftc -enable-testing --jobs 1 \
  --filter 'NivCloudPredictionTests|NivCloudOwnedContextTests'
```

For the negative control, replace only `NivCloudPrediction.swift` with the base revision, retaining the final test file. It must fail the 17 resumption assertions. Restore the candidate source for the passing run. The recorded execution script documents the actual isolated paths and sequence; it includes guards against overwriting completed evidence.

## Receipt integrity

All 25 receipt payloads are gzip-wrapped without rewriting their original bytes. `INDEX.json` records compressed and original byte counts and SHA-256 values. It excludes its own digest so that formatting the index does not alter the payload contract. Verify from the repository root:

```sh
python3 scripts/hanlin-hebrew/context-development/verify_receipts.py \
  scripts/niv-cloud/owned-context/receipts
```

Source manifests, command and exit receipts, full logs, formatter result, the package declaration, actual paired runner, binary identity and comparison are retained. The initial comparison's legacy binary glob found no file; the separate binary receipt records the actual Swift Build output after locating it. No binary, model or corpus is added to the app by these receipts.
