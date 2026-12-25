# Voice typing

Start recording immediately, even while a model loads or writes an earlier dictation. `Listener` tracks recording and writing separately. Give `VoiceModel.write` only finished recordings and deliver them in spoken order. Cancel keeps the transcript without typing it.

## Where dictation runs

- With the app’s mic on, the keyboard signals `Listener` in the background through [KeyboardStore](../../Packages/KeyboardModules/Sources/KeyboardStore/AGENTS.md)’s `Dictation`. Keep the mic open until writing finishes so iOS lets the app run. The app and Control Center switches override Keep Mic On. Switching off finishes the dictation first.
- With it off, [FullKeyboard](../../Packages/KeyboardModules/Sources/FullKeyboard/AGENTS.md)’s `LocalDictation` records and writes in place. `Transcripts.takeMade` imports the recording and writes any missing transcript.
- For model changes see [VoiceModels](../../Packages/Voice/Sources/VoiceModels/AGENTS.md), shared [VoiceCore](../../Packages/KeyboardModules/Sources/VoiceCore/AGENTS.md) and [VoiceEditor](../../Packages/Voice/Sources/VoiceEditor/AGENTS.md). Keep `DictationWriting`’s check that Clean edited what was said.

## Opening the app

Use `iikb://dictate` only when local dictation can’t start. Keep the `KeyboardHost.returns(to:apps:)` guard. Leaving a share sheet, notification reply or markup editor can destroy the draft. Host detection is best effort and absent in App Store builds.

In `SceneDelegate.listen(thenOpen:)`, start listening before reopening the host. Never reopen iikb itself, which can quit the app mid-load. If return fails, stay on the current page. Drive `DictationBar` from `Listener.shown`. A full-screen view once missed a callback and stayed up in Split View.

A keyboard-triggered App Intent failed to start the mic on the Duo even with a Live Activity. We removed Picture in Picture (78a171b1) because it covered other apps and closing it left the mic on. Starting the mic under it was never verified on the Duo.

## Audio

- During screen recording or mirroring, release the idle mic so iOS can save the recording. Restore the prior hold when capture ends, as after a call.
- For routing see [VoiceCapture](../../Packages/Voice/Sources/VoiceCapture/AGENTS.md). Log audio ports by type. Device names can identify people and `VoiceLog` goes into backups.
