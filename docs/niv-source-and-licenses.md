# Niv — corresponding source, build instructions and third-party licenses

This is the source for the non-commercial Niv keyboard beta. The original iikb project and the fork's own MIT-licensed code are covered by [LICENSE](../LICENSE). Third-party code, weights and language data retain their respective licenses. The MIT notice does not relicense them.

## Corresponding source for KenLM

Niv uses KenLM (query engine), upstream [kpu/kenlm](https://github.com/kpu/kenlm) at `4cb443e60b7bf2c0ddf3c745378f76cb59e254e5`. KenLM is licensed under LGPL-2.1-or-later, except for components identified in its notices. The copy used by Niv, its C++ bridge, headers, source hashes and license texts are in [Vendor/NivKenLM](../Packages/KeyboardModules/Vendor/NivKenLM). The Swift package manifest specifies the compiled files, defines and compiler settings. The corresponding complete application source and build scripts are in this same source revision.

Niv's terms permit modification for the recipient's own use and reverse engineering to debug those modifications, as required for the use of KenLM under LGPL 2.1 section 6. Nothing in Niv's own licensing terms restricts the recipient from exercising those rights.

### Rebuild or relink with a modified library

On a Mac with Xcode 27.2, XcodeGen and Git:

```sh
git clone https://github.com/davidpovarsky/iikb.git niv-source
cd niv-source
git checkout niv-source-20261211-b27
xcodegen generate
mkdir -p iikb.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
cp Package.resolved iikb.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/
xcodebuild -project iikb.xcodeproj -scheme iikb -configuration Debug \
  -xcconfig ci_scripts/appstore.xcconfig -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

To rebuild using a modified interface-compatible KenLM, edit or replace its sources under `Packages/KeyboardModules/Vendor/NivKenLM/src` and the bridge if necessary, regenerate the project and run the build again. The library is compiled and linked with the application and keyboard extension by SwiftPM. The supplied binary language models are runtime inputs; retraining them is not required to recompile the library. For training and data provenance see [native engine instructions](../scripts/hanlin-hebrew/native-engines/README.md).

For your own device build, use your own Apple development team and the appropriate bundle identifiers and App Group consistently across the app, keyboard extension and controls. Configure your team in the untracked `Config/Team.xcconfig`, select your own signing identity/provisioning in Xcode and build the iikb scheme. The original distributor's private signing keys are not required or provided. Apple platform signing and installation requirements still apply.

### Building without the diagnostics kit

"Report a Problem" in the app comes from iTorahDiagnosticsKit, a separate package that is not public yet. It is linked only into the app, never into the keyboard. Without access to it, replace the contents of `Config/diagnostics-kit.yml` with `{}` before `xcodegen generate`. The rest of the app and the keyboard build unchanged.

## Third-party materials

- iTorahDiagnosticsKit: parts are derived from [Yuedu-reader](https://github.com/CHANG-JUI-LIN/Yuedu-reader/tree/cba03375ad378a69479ab37d89fd5f88970a0bcc) under MPL 2.0. The revision is pinned in [Config/diagnostics-kit.yml](../Config/diagnostics-kit.yml).
- KenLM: [upstream license and notices](../Packages/KeyboardModules/Vendor/NivKenLM/LICENSE), [LGPL 2.1 text](../Packages/KeyboardModules/Vendor/NivKenLM/COPYING), and component licenses in that directory.
- SymSpellSwift: [MIT license](../Packages/KeyboardModules/Vendor/NivSymSpellSwift/LICENSE), pinned source and bridge in the repository.
- Android LatinIME: notices and corresponding native sources in [Vendor/NivLatinIME](../Packages/KeyboardModules/Vendor/NivLatinIME).
- Hebrew wordlists, trained models and corpus-derived indexes: [language-resource directory](../Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages), including the provenance JSON, source locks and original attribution/license files. Dicta material is CC BY-NC 4.0 and must remain non-commercial with attribution and applicable notices. This document is not a commercial-use clearance.
- FUTO Swipe: [weights license](../Packages/KeyboardModules/Sources/KeyboardEnglish/Resources/SWIPE-LICENSE); separate from the application's MIT license.
- Other package dependencies: their upstream licenses and pinned versions in the package manifests and Package.resolved.

No private user typing or account data is part of these Hebrew language models. The release's bundled resource manifest identifies the data files used by the keyboard. Redistribution of a modified build must preserve the applicable notices and meet the licenses of the included components.

