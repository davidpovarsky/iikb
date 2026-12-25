# iikb on Android

Match iOS’s look and touches. Draw our own glyphs for SF Symbol names. Keep Apple’s fonts and symbols out of the APK.

## Keyboard

- Kotlin’s `keyboard/IikbService` sends each event to Swift’s `KeyboardCore` in one batch edit, then renders the JSON `Frame`. `KeyboardView` draws the keys. Compose draws overlays and app pages.
- Keep `Native.kt` and `Sources/KeyboardAndroid/Bridge.swift` in sync. JNI looks up names that release builds can strip (`app/proguard-rules.pro`).
- `HostDocument` converts Swift character counts to UTF-16 units for Kotlin’s `Field` and Android’s `InputConnection`. In a chat, `Keyboard.typing` targets the chat line instead.
- Exclude password and no-learning fields from sources and clipboard history. Never save sensitive clips or send chat drafts to sources.
- The keyboard records directly. Keep recording independent of Parakeet’s queue. Bound memory with `voice/Windows`. Use Android’s recognizer only when selected. Only type into the original field while the keyboard is visible (`fieldCount`). Recovered recordings go to Transcripts only.
- Use Android Auto Backup. Keep recordings, models and unsent messages in `noBackupFilesDir`. The personal iOS backup service stays out of this shared APK.

## Build and test

Run from the repo root with matching Swift and Android Swift SDK versions, JDK 25 and NDK r30.

```sh
scripts/android                      # arm64 release APK, local only
scripts/android --emulator drive.sh  # install and run the script on the Mac under one lock
scripts/android-shots                # light and dark parity shots, filter with SECTIONS or redirect with OUT
```

The Mac emulator is shared. Drive it through the wrapper or hold `lockf -k /tmp/iikb-emulator.lock` on the Mac. Without `-k`, two runs can lock different files. Close it when done with `adb -s emulator-5554 emu kill`.

## Release

**Copying `iikb-<versionName>.apk` into `~/.local/share/iikb/android/builds/` triggers publication** of the newest build to the public download page and Firebase Beta testers. Keep the same release key for updates. Gradle builds unsigned without `~/.local/share/iikb/android/release.properties` or an override (`IIKB_ANDROID_KEYS`).

Write changelog lines for Android readers without comparing to iOS. `changelog.tsv` rewords past entries by commit hash. A hash alone hides the entry.
