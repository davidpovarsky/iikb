# Hanlin Hebrew keyboard lab

Upstream iikb: 7510ab5f5df8e921f802aa0fb9c4f4de12d9b940 (MIT); separate app id `com.itorah.iikblab`, extension `.keyboard`, controls `.controls`, group `group.com.itorah.iikblab`. Hebrew default and on-keyboard Hebrew/English selection. Upstream features are retained; the App Store configuration excludes upstream private-API implementations.

Hebrew dictionary: 196,311 encoded entries, 2,150,592 bytes; original CC0 source, see `Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages/he-PROVENANCE.md`. Weights are heuristic, not corpus frequency; 142 original example phrases cover modern, rabbinic and Aramaic contexts. This is a lightweight offline baseline, not a trained language model. No remote AI service required.

Hebrew resources cover app strings, keyboard labels, extension metadata and all six Settings.bundle panes. Full dynamic-string and native pixel parity require runtime QA. Use `xcodegen generate` and the upstream `ci_scripts/appstore.xcconfig` for App Store-compatible builds. The lab does not alter the original app's bundle ID or App Group in any other repository. TestFlight requires Apple Developer registration, signing profiles and valid signing identity for these new IDs.

11-inch iPad QA on iPadOS 27.2: both lab and system keyboard were launched for reference. Hebrew punctuation, secondary digits, key widths and return-key placement were corrected in pad layouts, and observed untranslated Home labels were localized. Source was built with upstream APP_STORE flags. Some iPad controls still differ from Apple's because iikb preserves its own feature toolbar; full visual parity and physical hardware acceptance remain separate.
