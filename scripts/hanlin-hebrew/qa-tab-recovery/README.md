# Niv tab recovery acceptance

Dedicated simulator-only external UI tests. Generate the harness with XcodeGen. Install the exact app under test separately, then run the matching test against bundle com.itorah.niv.

- On B15, testLegacyEditInventory observes native editing and testRemoveLegacyTabs removes tabs via native drag gestures and relaunches.
- Without deleting the app or its data, upgrade to the candidate and run testNewSettingsAndRestore: recover the migrated layout, remove an optional tab, restore all and relaunch.
- testProtectedTabsAndSettingsNavigation attempts to remove Home and Settings, then opens the new settings row normally on iPad.
- testPhoneRestore exercises the compact layout.

Use a dedicated QA device with synthetic data. Never run removal on a personal installation. The legacy and candidate steps are deliberately distinct; do not run legacy cases on a release device.
