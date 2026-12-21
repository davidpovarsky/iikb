# The app's Clipboard tab

## Sub-features

The same history the keyboard's clipboard panel keeps (`ClipboardStore`, in the App Group's `Library/clipboard/history.json`, with a copy in the keyboard's own container that a group without a history takes): Pinned first, then by day, newest first, each row its text or a thumbnail over the time it was kept, under a search field. A tap copies an item again and shows "Copied"; holding offers Copy, Share, Pin or Unpin and Delete; the … menu has Clear History, which keeps what's pinned. When the app comes forward it keeps what's on the clipboard, once the keyboard has started the history and Full Access and Paste from Other Apps are on; until then a card says which to turn on.

## How to get to it (user POV)

Copy something in any app with iikb's clipboard turned on, then open iikb › Clipboard.

## Driving it

For Duo screenshots with synthetic history, run `scripts/ci 'python3 shots/demo/make.py build/demo && CLIPBOARD=build/demo/clipboard.json PAGES=clipboard scripts/sim duoapp v1'`.

`ClipboardHistoryTests` covers order, pins, search and merging histories. `ClipboardStoreTests` covers the simulator’s pasteboard and older keyboard copies.
