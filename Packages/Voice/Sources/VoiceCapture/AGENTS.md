# VoiceCapture

`Microphone` records immediately into KeyboardStore’s `Recording`. App/Voice’s `Listener` handles interruptions, transcription and background time.

- Keep playback routes and music intact. Listing inputs must never activate the session or enable HFP. Only a picked Bluetooth mic may use HFP. Its speaker and mic can have different UIDs, so match by name. Keep device names out of logs.
- Prefer the front cardioid. A single mic lost seconds of speech on the folded Duo. Apple’s voice processing rerouted playback and left 19 of 436 recordings silent. Check `capture` and `unaimed` with `scripts/voicehealth.py`.
- Restart by choice only in the foreground. iOS can refuse a background start. Recover from route changes and media resets within the same recording.
- Keep the meter and recording on channel zero. A whisper can peak below 100/32767. Treat the input as dead only if the entire recording is silent (every sample zero) and lasted at least a second.
