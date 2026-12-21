# App

Keep each feature in its own folder, shared views in `Design/`, and launch, status and backup at the root. See [Voice](Voice/AGENTS.md) for dictation and [The app](../docs/design.md#the-app) for page designs.

## Pages

- Follow Raycast’s iOS look with `AppStyle` and `Design/Components.swift`. Use [Helvetica Neue](../brand/BRAND.md) for titles and big numbers.
- Use the system tab and navigation bars so iOS can place controls as the Duo folds. Include `MicSwitchItem` outside Settings. On pushed pages use `backInSideBar(_:)` for one Back button under the status icons, even on the upright open Duo. Preserve the edge swipe (`BackTests`).
- Lay out by window width with `Arrangement` and `Panes`. Home stacks its dashboard in tall windows. Use `KeysHere` to show only the layout settings the keyboard applies on this device.
- Keep settings in Settings. Use [Router](AppDelegate.swift) for shortcuts and edit links from the keyboard. It keeps the snippet or quicklink editor open over Settings as the window switches between one and two columns.

Check layouts with `scripts/ci 'PAGES=home scripts/sim duoapp v1'` or `ipadapp` in place of `duoapp`. Pick pages from `APP_PAGES` in [scripts/sim](../scripts/sim).

## Shared data

- Clipboard uses the keyboard’s `ClipboardStore`. Only catch up when the keyboard has started the history and iOS allows reading without a prompt.
- The app keeps [transcripts and recordings](../docs/backup.md#transcripts) in its own container. Publish text to the keyboard through `TranscriptFeed` at launch and on changes. Keep model output, typed text and the final field distinct. Recover unfinished recordings on launch without typing them.
- Keep [device stats](../docs/stats.md) separate. The app reads [each computer](../docs/computers.md) directly.
