# VoiceEditor

`Editor` returns a candidate. Only KeyboardCore’s `DictationWriting.written(_:edited:)` decides what to type. `scripts/clean` runs this source on Linux and macOS even when VoiceModels disables the model.

- Change the model in `Weights.shipped`. Pin an immutable release asset and check it with `scripts/clean`. Greedy replies can differ across CPUs on near ties.
- Parse special tokens only in the prompt frame. Spoken markup must stay text. Filter replies to ordinary and byte tokens because llama.cpp can emit added tokens like `</think>` even with special tokens suppressed. Discard empty or truncated replies.
- iOS denies background GPU access. Keep weights mapped in place on CPU. Remeasure `Weights.memory` from llama.cpp logs when changing context or batch size. Clean 1 used 112 MiB of KV cache, 77 MiB of scratch and under 1 MiB of output on Linux.
