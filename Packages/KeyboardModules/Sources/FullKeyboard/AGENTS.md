# FullKeyboard

Start at `FullKeyboardViewController`. For a feature like Chats, voice or snippets, see `KeyboardExtension.swift`. Hold `KeyboardSurface` weakly and write through it so input follows the active document, including a chat.

- Draw from `hostField` and the engine. An asynchronous reply can arrive after iOS tears down `textDocumentProxy`. Reading it during a redraw can crash.
- iOS can keep the input view after its controller dies. Remove its subviews on teardown. It can also kill the process while the app is in front, so keep drafts on disk.
- A disappearing field ID on iPad can mean teardown. Keep the open chat until a different field appears. After Allow Photos, iOS can rename the field, so `KeptChat` also accepts the requesting host process. Use PhotoKit with the app's permission. The system picker can hang inside a keyboard.
- Sources need Full Access and known host text. Never send panel documents or private fields (`InputTraits.isPrivate`). End the typing log before the first private field and leave it off for that controller.

## Opening apps and knowing the host

Use `KeyboardSurface.host` for host identity. Since iOS 26.4, `KeyboardHost` matches the host process ID against UIKit's private keyboard arbiter. Keep private calls out of `APP_STORE` and handle an unknown host. A host ID identifies neither a conversation nor where a copy came from. Keep per-app picks local, including GIF recents.

Open links through the controller's responder chain. Check `host.canReturn` before leaving for dictation or photo access. Leaving a share sheet can close it and lose the draft.

For vertical trackpad moves, `FieldLines` can read matching text and line rectangles through private accessibility calls in the simulator. On device use a measured field, then sentences (docs/trackpad.md).

## Dictation

Voice needs Full Access. When the app's mic is on, `VoiceInput` signals the app. When it's off, `VoiceExtension` tries `LocalDictation` first. A failed start can open the app. Pass local recordings to the app through `Dictation.Made` even when the keyboard couldn't transcribe them.

- iOS blocks direct recording in keyboards. Prepare the hidden `WKWebView` after the first frame or iOS may drop the keyboard. Check the app's permission too, since the extension caches its launch-time answer.
- WebKit's call mode needs echo cancellation for usable levels. After interruptions, resume the audio context and reopen a stuck track. Preserve the audio tail and buffer flush on stop or the last word gets clipped. WebKit can leave other audio paused, so keep `resumeOthers`.
- Respect `KeyboardDictation.Room` and the Neural Engine check. Running Parakeet's encoder on CPU can exceed the extension's memory limit.
