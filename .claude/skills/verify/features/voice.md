# Voice typing

## Sub-features

Voice needs Full Access. With the app’s mic off, tapping the mic first tries `LocalDictation` in the keyboard. If startup fails and the host supports a safe return, iikb opens the app to record. Otherwise it asks you to turn on the mic in iikb. Tap again to stop. While one dictation is being written, a new tap can start another. Results arrive in spoken order.

Keep Mic On (Settings: Off, 30 Seconds, 1 Minute, 5 Minutes (default), 15 Minutes, 1 Hour, Until Turned Off): after a dictation the app keeps the microphone running in the background for that long, dropping its audio, and holds `Library/mic.lock` in the App Group. While the lock is held the mic has a green dot and a tap sends `Dictation.Signal.start`, so the app doesn't open; holding the mic turns the microphone off. Another app taking the microphone (a call) or the engine stopping on a route change turns it off at once.

## How to get to it (user POV)

Tap the mic beside the suggestions, talk, tap it again.

## Tests

- `scripts/coretest` covers recording decisions, draft tracking and writing style.
- `scripts/ci scripts/voicetest` exercises the mic controls with `scripts/voiceapp.py` simulating the app.
- `scripts/ci scripts/keyboardvoicetest` plays synthetic speech through the simulator’s mic and checks that the keyboard starts, hears audio and stops. Check transcription on a phone.

## Gotchas

Check interruptions and audio routing on a phone. Only an explicitly selected Bluetooth microphone may use the call route. Opening the app from a keyboard uses the responder chain and is subject to App Review 4.4.1.
