# Cold modern Hebrew context scoring

This development candidate reads conditional probabilities from the original, bundled KenLM query engine. It averages that probability with the existing context distribution only for a manual next-word request in modern mode, with the calibrated policy and no personal evidence for the current context. Prefix suggestions, automatic correction, observed context, mixed and sacred modes, and fallback policies retain their previous scoring path.

The bridge distinguishes unavailable context from a word outside the model vocabulary. An unavailable context returns no score and preserves the previous path. An out-of-vocabulary target has zero probability mass in an available model. Every candidate therefore participates in the same mixture; unknown words cannot bypass a scale applied to known words.

No upstream KenLM implementation, model, vocabulary, corpus, license, private input or confirmation fixture is changed by this scoring candidate.

## Measured development evidence

Baseline is merge 926e02135e2255ac704b07f4f3036c3f736e12e6, preserving PR 10 and PR 11. Measurements used original shipped resources on an M4 Mac with Xcode 27.2 and Swift 6.4.2.

The existing 70 modern development targets improved from 5 to 6 cold top-three hits. Candidate coverage remained 19/70. Learning after one observation remained 70/70, and the 12 synthetic learning cases remained 12/12. All mixed/sacred rows, including their diagnostic output, were exactly equal. Every measured automatic-change and weak-prefix-leak count remained zero.

This is a small development improvement, not held-out acceptance, broad modern-Hebrew quality, installed-device latency or Apple parity. The independent confirmation sample remains unopened by the language developer.

The first probability prototype was rejected because OOV fallback bypassed the mixture scale. Its cold total stayed 5/70; its patch and receipts are retained separately. The corrected mixture is measured in the normalized receipts.

The existing six focused Core suites passed 35 tests. The original-model bridge suite passed four tests, including invalid/unavailable context, OOV mass, context reset, and exact prefix/correction/observed-context boundaries. The four native tests use the real shipped models and dictionaries. An initial SSH/Python source-encoding failure occurred before the extra guard ran; that receipt is preserved and the exact source was subsequently transferred as ASCII base64 and tested.

## Reproduction

On an admitted native macOS host with this tracked checkout and its resources:

```sh
DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer python3 scripts/hanlin-hebrew/cold-context/run.py --out build/cold-context-development
```

The script refuses to overwrite an existing output directory. It builds the production Core, native bridge and original vendors in an isolated package, runs the focused tests, and evaluates the existing development inputs. It records source/resource/fixture hashes, command logs, compiler version and binary hash. It does not read held-out data. The evaluator executable can be handed to a separate acceptance operator after source freeze; its arguments are the resource directory and a JSON array of domain/context/target records.

The original full Core suite, the installed extension, physical keyboard input and matched Apple comparison remain separate gates.
