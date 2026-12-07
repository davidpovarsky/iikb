# Hanlin Hebrew overlay

This directory contains the product-specific data tooling. Upstream `main` is an unchanged tracking branch; our patches are in `feature/hanlin-hebrew-language-and-editing`. Do not push to upstream.

Sources: pinned htext Sefaria v3.1 public-domain/CC0 editions, Tatoeba Hebrew sentence export with attribution, and the CC0 Hebrew validity list. Exact source hashes and notices ship with KeyboardStore/Resources/Languages. The current corpus contains 6,077,306 token occurrences; this is not an independently deduplicated count of original writing. Training uses no personal keyboard data.

To regenerate: obtain the pinned source files in the existing private language-data workspace, run `build_hebrew_pack.py` there, then `prepare_resources.py <pack> <out>`. Use upstream `LexiconBuilder` with the merged TSV to compile HXL2. The context index is HXC1, mapped read-only at runtime. Copy the generated he.lexicon and he.contexts and the rights/provenance notices to the original KeyboardStore language resource folder. Keep he-context.txt as curated fallback. Preserve the native corrector, touch learning, UI, and undo history.

For the neural experiment, place train_hebrew_network.py in a subdirectory of the pinned data workspace (its parent must contain the same source corpora). Run with Python 3.12, numpy 2.2.6 and torch 2.7.1 CPU. It writes weights.f32 and vocab.txt only if the final quality gate passes. Use the original NetworkBuilder to pack HXN1, then retain he-neural-metrics.json and the generated he.network.
