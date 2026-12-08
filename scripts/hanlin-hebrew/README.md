# Hanlin Hebrew overlay

This directory contains the product-specific data tooling. Upstream `main` is an unchanged tracking branch; our patches are in `feature/hanlin-hebrew-language-and-editing`. Do not push to upstream.

Sources: pinned htext Sefaria v3.1 public-domain/CC0 editions, Tatoeba Hebrew sentence export with attribution, and the CC0 Hebrew validity list. Exact source hashes and notices ship with KeyboardStore/Resources/Languages. The current corpus contains 6,077,306 token occurrences; this is not an independently deduplicated count of original writing. Training uses no personal keyboard data.

To regenerate: obtain the pinned source files in the existing private language-data workspace, run `build_hebrew_pack.py` there, then `prepare_resources.py <pack> <out>`. Use upstream `LexiconBuilder` with the merged TSV to compile HXL2. The context index is HXC1, mapped read-only at runtime. Copy the generated he.lexicon and he.contexts and the rights/provenance notices to the original KeyboardStore language resource folder. Keep he-context.txt as curated fallback. Preserve the native corrector, touch learning, UI, and undo history.

For the neural experiment, place train_hebrew_network.py in a subdirectory of the pinned data workspace (its parent must contain the same source corpora). Run with Python 3.12, numpy 2.2.6 and torch 2.7.1 CPU. It writes weights.f32 and vocab.txt only if the final quality gate passes. Use the original NetworkBuilder to pack HXN1, then retain he-neural-metrics.json and the generated he.network.

## Niv prediction v3

HXC2 adds per-domain (modern Hebrew, Torah Hebrew, Aramaic) context counts for up to three prior words, with support and distinct continuation counts. The pack builder reserves normalized sentences by hash before counting. Run `build_context_v3.py --source <pinned-data-root> --out <new-output-dir>`. Keep the old HXC1 file and all existing dictionary files. The new pack and provenance are added, not replacements.

The expanded HXN1 model retains the original 8,000 vocabulary items and adds 8,000 words. In the pinned data root, place `train_hebrew_network_v3.py` in a dedicated candidate directory; it expects the original neural-v2 artifacts in the root's neural-v2 directory. Only export after its model quality gate. Pack with NetworkBuilder; keep the metrics and both network files. No private text or online requests are used.

The runtime combines frequency evidence, learned continuations, lexical frequencies and neural probabilities for Hebrew completions and corrections. Next-word ranking also uses calibrated reciprocal-rank fusion with HXC1; contexts with learned personal continuations retain the personalized scorer. English uses its existing path. Both corpus formats and model generations remain supported.

Run `benchmark_v3.swift` against the actual compiled Swift KeyboardCore module, with language resources and the reserved dev/test JSON. Compare legacy mode (old corpus and network) with weighted mode (HXC2 plus HXC1 ranking signal and the v3 network supplied as the fourth argument). Prefix top-2 excludes the literal slot. Model evaluation does not measure whole-document generalization, typing accuracy on a physical iPad, or end-to-end latency. Do not use reserved test samples to choose weights.

## Native AOSP LatinIME supplement

The native C++ engine is pinned to AOSP 127336e9f29d69607eab55982324b210279ae8c5. The vendor tree includes the original 82 translation units, Apache notices, the original JNI header from libnativehelper aef2939781fc0b57b4477df7160935cdf5697919, and three small platform-only adaptations (optional Java logging, native geometry initialization, result extraction). The original suggestion algorithms are unchanged. The native binary dictionary was produced by the upstream v403 writer: all 94,799 original Hebrew entries and frequencies survived round-trip validation. Its source has no n-gram records. Keep the existing Dicta, HXC1, HXC2, HXN1 and personal learning resources intact.

LatinIME is a supplementary manual candidate generator. It receives actual Niv key frames and taps, uses exact input when coordinates are unavailable or the split keyboard repeats keys, opens its dictionary read-only, and serializes native process-global state. It never replaces a valid word, automatic correction, the literal, the leading Niv suggestion, or a useful existing secondary candidate. Only one validated Hebrew alternative can be added when the second slot is weak. The primary Hebrew next-word engine and English remain unchanged.

The native source and dictionary manifest are in Vendor/NivLatinIME/PORT-PROVENANCE.json. Reproduce the native dictionary with tools/prepare_words.py and tools/build_dictionary.cpp using the pinned wordlist. The original source checkout remains unmodified. benchmark_latinime.swift compares actual production Corrector paths with and without the supplement and uses the native engine with real Niv geometry. Synthetic single-edit typos are excluded if the mutated word is already known by Niv or Dicta. Benchmark scores are not physical device acceptance or a measure of all real-world errors.
