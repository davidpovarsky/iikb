# VoiceModels

`VoiceModel` prepares the app’s selected model. VoiceCore’s `SpeechModel` chooses the provider. App/Voice’s `Listener` queues writes in order while the next dictation records. Wait for the selected Parakeet even during compilation. Never substitute Apple while it loads.

- Core ML keys compiles by path. The App Group path survives installs, though the Neural Engine still recompiles the encoder. On the Duo, v3 took 17–37 seconds and about 500 MB of writes after an install, then reloaded in 0.1 seconds. Release it when idle. Ultra took 3–6 minutes on every load, so keep it warm. See `scripts/voiceprobe`.
- **Clean uses rules.** `CleanModel.ships` is false because Clean 1 dropped intended words more often than it helped. Evaluate replacements end to end with `scripts/voiceloop`.
- Dictation must never wait for Clean’s download. Check for twice `Weights.memory` free before loading alongside Parakeet to avoid background termination. Log costs and lengths, never words.
