# GIF search and the clipboard

## Sub-features

The GIF tool at the bar's left opens KLIPY's trending GIFs in two rows that scroll sideways (one in the compact layout), each at its own aspect ratio. The keys type into "Search KLIPY", and a search goes out as you type, one at a time (`GifSearch`). A tap puts the GIF on the clipboard and the search row says "Copied. Paste it, or hold a GIF to drag it in."; holding one drags it into the app's field; the clock shows the GIFs you sent. It needs Full Access and a KLIPY key in `Packages/KeyboardModules/Sources/FullKeyboard/Resources/Keys/klipy.key`; without a key there's no GIF tool.

The clipboard tool beside it opens what you copied, pinned first, newest first, with how long ago. The keys search it. A tap types the text into the app, or puts an image back on the clipboard; holding a row offers Pin and Delete. It needs Full Access and Settings › Apps › iikb › Paste from Other Apps set to Allow; the panel says which is missing, and Turn On opens iikb's page in Settings.

## How to get to it (user POV)

Tap the GIF or clipboard tool at the bar's left, before the suggestions.

## Tests

`ClipboardHistoryTests`, `PasteOfferTests` and `GifSearchTests` (`scripts/coretest`) pin the history's order, pins and search, how a link is named, the offer of what was just copied, and the one-request-at-a-time searching; `ClipboardStoreTests`, `GifTests` and `GifPanelTests` (KeyboardUITests) what's kept from a real pasteboard, how KLIPY's pages decode and what a tapped GIF puts on the clipboard; `KeyboardControllerTests` the menu and panels taking the keys' place and giving it back, and the menu's Cut with Full Access (only the installed keyboard may read another app's copy). `ExtensionTests.testAnotherAppsCopyReachesTheKeyboardWithFullAccess` (`scripts/verify`) copies text in the test runner, allows Paste from Other Apps when the panel asks, and types the copy from the panel.
