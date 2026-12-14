# Newline prediction context regression

Product commit: `3a3a4d279eee9213b08d4d731590e5c63cc7ebe1`.
Base: `07599ff4ae78e2bcb8e254a03d9031429b3fdaec`.

## Behavior

`Words.previous` previously required an ASCII space before recognizing a sentence boundary. Directly after a line separator it returned `nil`, although the same separator followed by an ASCII space returned the sentence-start context `""`. This lost `<s>` retrieval for cold predictions and prefix completions, including the start marker in longer backoff contexts.

The change recognizes `Character.isNewline` before the ASCII-space guard. New lines use the same context as the beginning of a field. Earlier-line words are excluded. Ordinary spaces, punctuation without spaces, tabs, and nonbreaking spaces keep their prior policy.

No model, corpus, lexicon, ranking weight, setting, cloud request, or training recipe changes. The independent confirmation set was not read. This is a synthetic source regression, not a claim of improved overall modern Hebrew accuracy or Apple parity.

## Paired native result

| Check | Original source | Candidate source |
| --- | --- | --- |
| Synthetic fixture | SHA `0eb6d26d85b8b25810d1acbe998c7db3969c073f1195c2736c2eb354abc8a959` | Identical |
| Tests and suites | 45 tests in 6 suites | 45 tests in 6 suites |
| Result | Native exit 1; 72 issues, all in five new newline tests | Native exit 0; all tests passed |
| Original tests | All 39 passed | All 39 passed |
| New boundary control | Passed | Passed |
| Strict Swift format | — | Passed |
| Controller resource stop | None | None |

The six new tests cover LF, CR, CRLF, NEL, Unicode line separator and paragraph separator; direct and space-indented line starts; an empty word and a typed prefix; one to four words of sentence-start backoff; exclusion of previous-line words; three Hebrew modes; unchanged literal and manual completion behavior; and unchanged host text.

The existing `NetworkTests`, `HebrewDomainTests`, `HanlinWeightedHebrewTests`, `NivCloudPredictionTests` and `NivCloudOwnedContextTests` ran without changes. The standalone package uses the original `TestDocument.swift` and an exact extraction of the shared `testLexicon` declaration from `TypingModelTests.swift`; the manifest identifies every source byte.

## Runtime and identity

Mac1 M4, 32 GiB RAM, macOS 27.2.1, Xcode 27.2 / 27B52, Swift 6.4.2. Only a private Core package ran, with one build job and no simulator or signing. The native command was:

```sh
/usr/bin/time -lp xcrun swift test -c release -Xswiftc -enable-testing \
  --jobs 1 \
  --filter 'NewlinePredictionContextTests|NetworkTests|HebrewDomainTests|HanlinWeightedHebrewTests|NivCloudPredictionTests|NivCloudOwnedContextTests'
```

Baseline: 2026-12-14 20:18:18–20:19:08 UTC; job `job_6622a76c6ccc`.
Candidate: 20:20:44–20:22:28 UTC; job `job_156ec78de817`.
Independent post-run censuses found all known owned PIDs absent, twice for each phase. Future RAM and new-disk allocations are zero; retained files were preserved.

The controller's measured peak descendant RSS was 1,932,853,248 bytes for the baseline and 1,857,847,296 for the candidate. Package disk peaks were 89,968,640 and 110,096,384 bytes. Both remained inside the 2 GiB / 128 MiB / 300-second envelope. Build wall time is not a keyboard latency measurement.

| Artifact | SHA-256 |
| --- | --- |
| Candidate Words.swift | `7d612e83c3b90ee71504091c8a471859f439e7da5fec83120038e08f6f8ac50d` |
| Baseline native test binary | `aaeae0c06226c471426d5e962dee0af55131c505abbab6f7d203625432863499` |
| Candidate native test binary | `5ce471622642e1910fb94039d2adf2be6455dbe53f5514fc02467dbc12c6e419` |

The baseline binary is retained at `/Users/m1/builds/niv-shani-language-e7c1ae98/evidence/newline-context-v1/baseline-1-tests.binary`.
The candidate binary remains in the private package at `/Users/m1/builds/niv-shani-language-e7c1ae98/build/newline-context/.build/out/Products/Release/KeyboardCoreTests.xctest/Contents/MacOS/KeyboardCoreTests`.

## Receipt integrity and integration

`receipts/INDEX.json` inventories gzip files by compressed and original byte counts and SHA-256. The raw failure and success logs, identical fixture, source manifests, finite controllers, provider output, actual entry, preflight, closure, formatting and acceptance receipts are preserved. Provider transport exit codes are separate from the native test result; the baseline's native exit 1 is retained.

```sh
python3 scripts/hanlin-hebrew/context-development/verify_receipts.py \
  scripts/hanlin-hebrew/newline-context/receipts
```

The existing CI verifier is extended with this receipt directory. Lior owns intake into `development/niv-product-v5-e7c1ae98` and integrated CI/build verification. Product-wide cold quality, installed Apple comparison, release signing and TestFlight are separate open gates.
