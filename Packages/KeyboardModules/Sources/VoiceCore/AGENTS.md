# VoiceCore

`SpeechModel` defines app and keyboard providers. VoiceModels manages the app’s selection. FullKeyboard’s `LocalDictation` runs the keyboard’s provider. Both Parakeet choices use v3 in the keyboard.

- The app downloads Parakeet and Apple speech assets. Check `Transcriber.isDownloaded` before loading in the keyboard. FluidAudio creates the folder before the download finishes. Either process can fetch Silero.
- Keep models in the App Group. Core ML caches compiles separately per process. Old installs accumulate gigabytes, so `AsrModelVersion.folder` clears stale compiles before loading.
- The keyboard can fit one window at a time and cannot afford the CPU encoder’s 425 MB. Propagate `OffNeuralEngine` as unavailable.
- Silero misses quiet speech in loud rooms. Silence alone cannot veto Parakeet. Keep the length and confidence checks in `Transcriber.write`.
- `Tools/VoiceBench` links `Parakeet.swift` and KeyboardStore’s `Recording.swift` with its own `AppGroup`.
