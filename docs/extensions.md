# Extensions

In Settings › Extensions, choose whether Voice and Chats appear on the keyboard. Turning off Voice stops the mic. Turning off Chats keeps your accounts.

## Adding a keyboard tool on iOS

Start with [SnippetsExtension](../Packages/KeyboardModules/Sources/FullKeyboard/SnippetsExtension.swift). One extension supplies three panels. Snippets always has a shelf in More. Quicklinks has one when you have a link, and you can open its panel from the bar even when the list is empty. The form opens only when there's something to fill in.

1. Give the tool a stable [extension ID](../Packages/KeyboardModules/Sources/KeyboardCore/Typing/ExtensionModel.swift). Set each [panel's owner](../Packages/KeyboardModules/Sources/KeyboardCore/Typing/Panel.swift) to that ID. Add the panel to `Panel.tools` for Customize Actions and [`MenuView.order`](../Packages/KeyboardModules/Sources/FullKeyboard/MenuView.swift) for a shelf in More. Give it a [title and icon](../Packages/KeyboardModules/Sources/KeyboardUI/Tools.swift) and a [shelf color](../Packages/KeyboardModules/Sources/KeyboardUI/MenuShelf.swift).
2. In FullKeyboard, implement [`KeyboardExtension`](../Packages/KeyboardModules/Sources/FullKeyboard/KeyboardExtension.swift). Keep the `KeyboardSurface` weak. Return the same [`PanelContent`](../Packages/KeyboardModules/Sources/KeyboardUI/PanelView.swift) instance for each panel across draws. Its results double as its shelf. Override `shelf(for:width:)` only to hide a shelf or draw it differently.
3. Register the initializer in `ExtensionRegistration.all`. For a pick that types plain text, follow [Transcripts](../Packages/KeyboardModules/Sources/FullKeyboard/VoiceExtension.swift) and call `surface.show(nil)`, `surface.write(.text(text))` and `surface.changed()`. Keep typing behavior in KeyboardCore. Snippets has its own surface for the active form so other tools don't receive its contents.
4. Exercise the shelf, the bar action and disabling the tool while open in [KeyboardControllerTests](../Packages/KeyboardModules/Tests/KeyboardUITests/KeyboardControllerTests.swift). Run `scripts/ci 'ONLY=-only-testing:KeyboardUITests/KeyboardControllerTests scripts/test'`.

### Network access

Every registration declares its access. The keyboard checks the enabled IDs first. For a network service it also requires Allow Full Access and a separate check for the user's choice of service, before creating the extension.

```swift
Self(id: .snippets, access: .onDevice, make: SnippetsExtension.init),
Self(id: .chats, access: .network { !ChatAccountStore.load().isEmpty }, make: ChatsExtension.init),
```

Chats can start once you've added an account. When you remove the last account or turn Chats off, the keyboard closes its panel and sends `.disabled` so [ChatsExtension](../Packages/KeyboardModules/Sources/FullKeyboard/ChatsExtension.swift) can stop its requests. A new service needs its own opt-in explaining what leaves the device and where it goes. Enabled IDs default to all on a fresh install, so membership alone doesn't establish consent. These extensions run in the same process and the access check controls when they start. Review what each one sends.

## Adding a transcription engine

Voice records the audio, sends the text back to the right field and keeps a transcript. A speech model takes a finished recording (16 kHz mono floats) and returns the words it heard. iikb applies your Dictionary and Writing Style.

For an engine that runs in the app, add a Swift file to [VoiceModels](../Packages/Voice/Sources/VoiceModels) and change [`VoiceModel.models`](../Packages/Voice/Sources/VoiceModels/VoiceModel.swift) to `SpeechModel.all + [.yourModel]`. The keyboard can open the app to record. The engine and its dependencies stay out of the keyboard.

For an engine that can also run inside the keyboard, put it in [VoiceCore](../Packages/KeyboardModules/Sources/VoiceCore) and add it to [`SpeechModel.all`](../Packages/KeyboardModules/Sources/VoiceCore/SpeechModel.swift) instead. Settings › Voice lists both kinds. Each model needs a unique, stable ID so updates keep your choice.

[Apple Speech](../Packages/KeyboardModules/Sources/VoiceCore/AppleSpeech.swift) uses the same engine in both places. Only the app can install speech assets. The keyboard passes Dictionary terms as hints.

```swift
nonisolated extension SpeechModel {
    public static let apple = Self(
        id: "apple", title: "Apple", detail: "Built into iOS.",
        app: .ready { try await AppleSpeech.write($0) },
        keyboard: .onDevice { try await AppleSpeech.write($0, vocabulary: $1, installs: false) },
        acceptsSavedRecordings: true)
}
```

For an engine with weights, follow [Parakeet](../Packages/KeyboardModules/Sources/VoiceCore/ParakeetModel.swift). The app can record while the model loads. Report a download fraction or `nil` while loading, then return a function that transcribes one recording. Set `keepWarm` only for engines too slow to reload between sessions.

[Whisper Small](../Packages/Voice/Sources/VoiceModels/WhisperModel.swift) is a complete app-only example. Build with `IIKB_WHISPER=1 xtool dev build` to include it in Settings › Voice. Ordinary builds leave out both the choice and the framework. Picking it downloads 190 MB once. The app checks the weights before each load, keeps them in memory while the mic is on or a recording is being written, and uses them for Transcribe Again. The keyboard opens the app when the mic is off.

On Linux, `scripts/whispertest` builds the same version of whisper.cpp, checks the model download and runs the [Swift decoder](../Packages/Voice/Sources/VoiceWhisper/Whisper.swift) on public recordings, including one longer than Whisper’s 30-second window.

A keyboard engine checks `available` before recording. Use `.managed` for a model the keyboard needs to preload and release under memory pressure. Give it the ID and title of the model that actually runs there. For example, when you pick Ultra, the keyboard can use the smaller v3 while the app uses Ultra.

By default a new model only receives dictations started with it. Apple Speech recovers unfinished recordings on the device. Set `acceptsSavedRecordings` to let an on-device model handle recovery and Transcribe Again itself. All models included in iikb run on device. Adding a cloud service would also need a separate opt-in that explains where the audio goes and keeps recovery local.

To measure load and transcription time on an iPhone, connect it to a Mac with Xcode and set up SSH access to that Mac under the host alias `mac`. Use an iPhone with a development build of iikb that includes the model and has the bundle ID `com.shahidy.iikb`. Run [`scripts/voiceprobe`](../scripts/voiceprobe) with the model ID and a test WAV, for example `scripts/voiceprobe apple sample.wav`. It copies the clip to the phone, relaunches iikb and transcribes the clip three times. Check accuracy separately against the words spoken.

## Connecting a chat service

A chat account connects the keyboard to a service you run. The service lists your chats, supplies their messages and handles sending. iikb draws the conversation and message box, with the same mic, suggestions and autocorrect you use in other fields.

```
you, in any app
  │ More, then a chat on the menu's Chats shelf
  ▼
┌──────────────────────────────┐  the keyboard grows once, to all of
│ ⊞ (DM) General Craft      🎙 │  the screen but the app's room (140 pt, 172 on the Duo)
│ is the build on? ███████     │
│ ███ Yes, 655 is on your Duo. │  reading and dictating: keys down
│ ( Message DM               ) │
└──────────────────────────────┘
  │ tap the box: keys come up under it, same height
  │ the box's ↑ sends to the open chat; return starts a new line
  ▼
iikb ──► your service ──► wherever it sends
     ◄── replies show as they come
```

Chats is about reading and dictating, so it opens with the keys down and the chat filling a keyboard grown for it. The chats are tabs in the bar; hold them to list every chat. With the keys up the tabs and More stay put, at the chat's top. The box has no mic of its own: the keyboard's mic (at the bar's end, or the Record Key while the keys show) dictates into it like any field, and ↑ grows in at its end once there's something to send, so a message is said and sent without the keys. A dictation leaves the keys up or down as they were and lands in the box as one edit, waiting for ↑. The paperclip beside the box puts your newest photos in the keys' place: tap up to ten to attach them, numbered in the order picked, and ↑ sends them with what's in the box as their caption. They show in the chat as one album, the caption under them, and a message that couldn't go is marked with a red !. Without access to your photos, which Full Access doesn't include, Allow Photos opens iikb for iOS to ask, or Settings once you've said Don't Allow. If the keyboard goes away with a chat open, as when the mic or Allow Photos opens iikb, the chat comes back as you left it in the same field, and never in another app. Tapping the box brings the keys up under it, with the bar's suggestions on them and the chat still above; tapping the messages puts them away. The keyboard keeps one height from the moment a chat opens, so the app above moves once. On a short screen, like the folded Duo held sideways, the chat takes room from the app so its tabs and box still fit over the keys or your photos.

## Writing a chat service

One file of TypeScript, on Bun. `extensions/iikb.ts` serves it; you write three functions.

```ts
// extensions/notes.ts
import { chats } from "./iikb.ts";

export default chats({
  name: "notes",
  list: async () => [{ id: "inbox", name: "Inbox", pinned: true }],
  read: async (chat, after) => ({ version: "1", messages: [{ from: "me", text: "buy milk" }] }),
  send: async (chat, text, id, photos) => { /* write it down */ },
});
```

- `list()`: the chats, `{ id, name, line?, pinned? }`. Pinned ones come first.
- `read(chat, after)`: the chat's messages, `{ from, text, pending?, files? }`, oldest first, with a `version` that changes when they do. `from` is `me` for yours. With `after`, hold the answer until the messages are no longer at that version, or about 25 seconds, so a reply reaches the keyboard the moment it's written.
- `files`, in a message: `{ name, url, type?, width?, height? }`, `type` its MIME type and a photo's `width` and `height` its pixels, so it takes its shape before it loads. iikb sends the account token only to the service's own origin. A file on another host needs an `https` link that works without the token. `chats()` answers every GET as a chat, so give a full address, or route file paths before calling `answer`. A photo (`image/…`) shows as one; a tap opens it large, and holding it offers Copy. Any other file shows as its name. A message that is only a file has `text: ""`; a photo's caption is its text.
- `send(chat, text, id, photos)`: your words, and the photos you attached, each `{ type, bytes, width?, height? }`, a JPEG or PNG and its pixels, up to ten. `id` names the message, so a retry after a lost answer can send it once. A message that is only photos has `text: ""`.

```sh
IIKB_TOKEN=secret PORT=2593 bun extensions/notes.ts
```

It listens on `127.0.0.1`; put it behind `https` on your own devices, for example `tailscale serve --bg --set-path /notes 2593`.

[hex](https://github.com/AVGVSTVS96/hex) serves one itself: your Telegram with hex as chats, the DM and General first, from its hub ([channels/iikb](https://github.com/AVGVSTVS96/hex/tree/main/channels/iikb)).

## Adding a chat account

Open Settings › Extensions › Add Chat Account. Enter a name, an address and an optional token. You can also open a link like this one and confirm the account in iikb.

```
iikb://extension?name=hex&url=https%3A%2F%2Fexample.ts.net%2Fhex&token=secret
```

Turn on Chats and Allow Full Access. Use `https`, or `http` for `localhost` or a `.local` address.

## What iikb asks

With `Authorization: Bearer <token>` when there's a token.

```
GET  <url>                      → { name, chats: [{ id, name, line?, pinned? }] }
GET  <url>/<chat>?after=<version> → { version, messages: [{ from, text, pending?, files? }] }
GET  <url>/<file's url>          → the file's bytes, with its Content-Type
POST <url>/<chat> { text, id, files? } → 2xx once it's sent
     files: [{ type: "image/jpeg", data: <base64>, width, height }]
```

iikb asks for the open chat's messages again as soon as each answer comes, and stops when the panel closes. It doesn't retry on a timer: a read that fails says so in the panel, and iikb asks again when you tap the chat, send, the network changes or the keyboard comes back. So keep your address answering through your own restarts, and hold a request you can't answer yet instead of refusing it, as hex does behind [its door](https://github.com/AVGVSTVS96/hex/tree/main/channels/iikb#the-door). iikb keeps each outgoing message on the device and marks it pending until the service responds with a 2xx status. While Chats is on, the keyboard tries again with the same `id` when it appears or receives messages. A chat service receives only the messages and photos you send in its chats.
