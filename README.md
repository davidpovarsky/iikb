<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/readme/header-dark.png">
    <img alt="iikb" src="brand/readme/header-light.png" width="838">
  </picture>
</h1>

**The best iOS keyboard. In the world.**

That's what we're building. iikb learns your thumbs, writes what you say, and puts your clipboard, emoji, GIFs, chats and tools beside the words you're typing. Apple's keyboard sets a high bar. We want to raise it.

Open source under MIT, for iPhone and iPad on iOS 26 and later, including the Duo, folded or open, with a beta for Android. [See it live](https://iikb.vercel.app).

| Typing | Menu | Chats |
| --- | --- | --- |
| ![iikb's keyboard with suggestions, the menu button and the mic in the bar](web/site/public/shots/kb-typing-light.webp) | ![iikb's menu: cut, copy and paste, then shelves of clipboard, transcripts, GIFs and themes](web/site/public/shots/phone-menu-light.webp) | ![A chat open in iikb, with tabs for each chat and a message box](web/site/public/shots/phone-chat-light.webp) |

Simulator captures of the current app, with made-up content.

## Familiar under your thumbs

Layouts, pop-ups, accents, the space bar cursor and the suggestion bar work as Apple's do, measured against Apple's keyboard in the same simulator on every iPhone and iPad size and each of the Duo's screens, in light and dark. Keys sit where Apple's do, except where the look moves them on purpose: Raycast's bottom-row widths, and on the Duo, keys that grow into the room each screen gives ([docs/design.md](docs/design.md) has every size). Haptics start at the strength Apple's keyboard uses, read off a real iPhone, with three steps softer and three stronger. Settings have Apple's names and defaults, except that auto-capitalization and auto-correction start off. Your Text Replacements still work.

## Make it yours

Five themes (Default, Clear, Physical, Mechanical and iOS 5), with controls for key spacing, roundness and haptic strength. The menu button sits at the bar's left edge and the mic at its right, both on glass; pick the theme from the menu too.

## Every screen gets its space

iPhone gets familiar key positions. iPad gets a number row and flick-down secondary characters. iikb also fits each of the Duo's screens: the cover upright and on its side, open and held wide or tall, and half folded. Open and held wide, hold 123 to split the keys for two thumbs. The app lays out every page for the screen it's on, in two panes beside the hinge when there's room.

## It learns where you tap

Each key remembers where your thumb really lands, from the words you keep and the letters you fix. If your grip changes, it catches up within a few taps. Autocorrect reads every tap with that in mind, and it only changes a word you spelled right when your taps fit another word better.

A test types 500 phrases twice with off-target thumbs. A keyboard that takes the nearest key and corrects with Apple's spell checker gets 85.2% of words right; iikb gets 97.7%. That's simulated taps against a spell-checker baseline, not Apple's complete keyboard ([how it's measured](PROGRESS.md)). On real people's taps, recorded on other phones and replayed on iikb's layout, iikb learns each person and gets 95.4% of words right on Google's tap typing set (10 people) and 93.7% on Vertanen & Kristensson's (26 people) ([where they're from](scripts/realtyping.py)).

The suggestion bar combines a small on-device language model with your learned word and phrase counts. It offers completions, next words, and corrections for runs with missed or mistyped spaces. A build from source also learns per app.

The app's Stats › Taps shows what it learned: a heat map of where your thumbs press, where each key's taps land, and the keys you miss most.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/taps-dark.png">
  <img alt="Stats › Taps: taps learned, how often they land on the key you meant, and a heat map of where your thumbs press" src="docs/taps-light.png" width="600">
</picture>

## Talk instead of typing

Tap the mic beside the suggestions. iOS doesn't let keyboards use the microphone, so the first time, iikb opens its app to start listening; swipe back to your app and keep talking (a build from source takes you back itself). The app can keep the mic on for as long as you pick, and while it's on, the mic starts and stops dictation right there, in any app; use the microphone switch in the app to turn it off. Cancel discards a recording without inserting it; its transcript is still kept for review.

What you say becomes text on the iPhone, written by the voice model you pick in Settings › Voice: NVIDIA's [Parakeet v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) (the default) or moondream's [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra), run on the Neural Engine by [FluidAudio](https://github.com/FluidInference/FluidAudio), or Apple's own. Parakeet v3 downloads once, about 500 MB; a dictation made while it gets ready is saved and written once it is. After that it writes 8.2 s of talking in 0.05 s on an iPhone (PROGRESS.md), and dictation is free, with no word limit and no account. Pick one of six writing styles, from formal to slang, for every app or one app at a time, in Settings or right in the bar where there's room. Dictation types the punctuation you say ("comma", "new line"), and Clean takes out what you take back ("sorry", "never mind", a word said over). The Transcripts tab keeps every transcript with its model, the original words when editing changes them, and available recordings for playback and sharing.

You can [add a transcription engine](docs/extensions.md#adding-a-transcription-engine) in Swift. iikb handles recording, the mic controls, writing style and inserting the result.

## Chats

Plug in a chat service and its chats open from the menu, in any app: read them, dictate a reply and send it without leaving the app you're in. A service is one TypeScript file with three functions, in [docs/extensions.md](docs/extensions.md).

## Emoji

Type a word like "pizza" and its emoji shows up in the suggestion bar; tap it to swap the word for it. The emoji key beside the space bar opens every other emoji, the ones you've picked first, and the keys type into its search, which finds emoji by name and keyword. Hold one for its skin tones. Settings can take the key away, leaving the bar's emoji.

## Sources

A source is a web service you plug into the keyboard. iikb sends it the text of the field you're typing in, in any app, and it can answer with a hint that shows above the keys: a tone check before you send a text, a reminder, anything it can work out from what you're writing. Add one in the app, or by tapping the link it gives you. The API is one JSON request and answer, in [docs/sources.md](docs/sources.md). [`sources/record.ts`](sources/record.ts) is one you can run yourself: it keeps a log of every message you send.

## Also

- A menu in the keys' place: cut, copy and paste in the bar, then your clipboard history, transcripts, GIFs, chats and themes, the newest a tap away, and held, any of them shown in full. The app's Clipboard tab shows the same history, pinned items first.
- A number row, Character Preview and skin tones.
- One-handed keyboard: hold 123 and slide left or right.
- Hold the space bar and slide to move the cursor, up and down by line or sentence ([docs/trackpad.md](docs/trackpad.md)), hold delete to erase whole words, flick down on iPad keys for their second character.
- Return, email, URL and search fields get the keys Apple gives them.
- Typing predictions and Parakeet speech recognition run on device. Network access covers model and language downloads, GIF search, app names from the App Store, copied links' site icons (only the site's name is sent), sources and chat accounts you add, and a backup server in builds configured with one. Sources receive field text. Chat services receive the messages and photos you send in their chats. Configured backups can include typing data, clipboard history, transcripts and recordings. See [backup behavior](docs/backup.md).

Swipe typing: slide across the letters and lift. On 400 real swipes replayed into both keyboards, its first guess was the word meant 88.2% of the time; Apple's keyboard got 88.0% on the same swipes. On iPhone and iPad, Spanish, French, German, Portuguese, Italian and Swedish download in the iikb app's Settings › Languages, each on Apple's layout. Swipe typing works in each; the next-word model is English only for now.

## Install

Join the beta on TestFlight: [testflight.apple.com/join/xSQ2sdYZ](https://testflight.apple.com/join/xSQ2sdYZ). Open the link on your iPhone, install TestFlight if asked, then install iikb.

On Android, download the beta from [iikb-android.vercel.app](https://iikb-android.vercel.app).

Then on the iPhone: Settings › General › Keyboard › Keyboards › Add New Keyboard… › iikb, and turn on Allow Full Access. iikb needs it for haptics, voice, GIFs, the clipboard, Stats, sources, chats and languages other than English. The clipboard also needs Settings › Apps › iikb › Paste from Other Apps set to Allow.

### Build it yourself

The TestFlight build leaves out the few private iOS calls App Review doesn't allow (`ci_scripts/`), such as returning you to the app you were typing in after dictation. A build of your own keeps them.

On a Mac, with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
xcodegen generate
open iikb.xcodeproj
```

Put your team in `Config/Team.xcconfig` (`DEVELOPMENT_TEAM = <your team ID>`) and run the `iikb` scheme. On Linux, build it with [AVGVSTVS96/xtool](https://github.com/AVGVSTVS96/xtool), a fork that keeps the app and App Group IDs (stock xtool installs a separate copy and drops the App Group); [scripts/AGENTS.md](scripts/AGENTS.md) has the details. A different team may need to swap in its own app and App Group IDs.

## How it's built

| Path | What |
| --- | --- |
| `Packages/KeyboardModules/Sources/KeyboardCore` | Everything the keyboard does: layouts, typing, autocorrect, the tap model, emoji search. Pure Swift with no Foundation or UIKit, so it also runs in the browser as WebAssembly. Unit tested. |
| `Packages/KeyboardModules/Sources/KeyboardUI` | Draws the keys, handles touches and haptics. |
| `Packages/KeyboardModules/Sources/FullKeyboard` | iikb's own keyboard on those: talks to the app, and adds GIFs, the clipboard and sources. |
| `Packages/KeyboardModules/Examples/` | A keyboard of its own built on `KeyboardCore`'s public API, for [docs/build-a-keyboard.md](docs/build-a-keyboard.md). |
| `Keyboard/` | The keyboard extension. |
| `App/` | The app: setup and settings, voice typing, Transcripts, Clipboard and Stats. |
| `web/site/` | iikb's site: Next.js and shadcn/ui, with the keyboard drawn live. `scripts/site` builds it into `web/dist`. |
| `android/` | iikb on Android: the same typing engine under a Kotlin input method. |
| `web/Sources/` | `KeyboardCore` built to WebAssembly by `scripts/web`, to show it still compiles there. No page loads it. |
| `UITests/` | Types through the real keyboard in the simulator. |
| `brand/`, `copy/` | The logo, README header and site images, and the words they use. `bun copy/facts.ts` counts every number the copy cites. |

Tests:

```sh
scripts/coretest   # KeyboardCore's tests on Linux, no Mac needed (about 25 s)
scripts/check      # builds the app and keyboard for the iPhone on Linux
scripts/ci scripts/test     # on GitHub's Macs: KeyboardUI on an iPhone Duo simulator, without the slow autocorrect scorer
scripts/ci scripts/uitest   # on GitHub's Macs: types through the real keyboard
```

[AGENTS.md](AGENTS.md) explains the design and the scripts; [PROGRESS.md](PROGRESS.md) is the build log, with every measurement.

## Build your own

iikb's typing engine is yours to build on. Draw the keys your way, and `KeyboardCore` handles Apple's layouts, autocorrect that learns your taps, and the suggestion bar. [docs/build-a-keyboard.md](docs/build-a-keyboard.md) walks through it, and [MinimalKeyboard](Packages/KeyboardModules/Examples/MinimalKeyboard/KeyboardViewController.swift) is a working keyboard in one file.

## License

The original iikb code and Niv’s own code are MIT-licensed. Third-party libraries, weights and language data retain their respective licenses. Niv is currently a non-commercial beta. See [LICENSE](LICENSE) and [Niv source, build instructions and third-party notices](docs/niv-source-and-licenses.md).


[מפת הקוד · Project code atlas](CODE_ATLAS.md)
