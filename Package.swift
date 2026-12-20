// swift-tools-version: 6.2
import Foundation
import PackageDescription

/// `IIKB_STAGE=1`, which only scripts/expo build sets, builds the app with the keyboard's stage (App/Stage): FullKeyboard
/// linked into the app and `STAGE` defined. No build that ships has either.
let stage = ProcessInfo.processInfo.environment["IIKB_STAGE"] != nil

let settings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "iikb",
    defaultLocalization: "en",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "iikb", targets: ["iikb"]),
        .library(name: "Keyboard", targets: ["Keyboard"]),
        .library(name: "Controls", targets: ["Controls"]),
        .library(name: "NivActionSettingsUI", targets: ["NivActionSettingsUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/davidpovarsky/iTorahShortcutsKit.git", revision: "ca0389b9496456edad21dd362e97eea2bcf0efd6"),
        .package(url: "ssh://development-server/mnt/development/projects/iTorahDiagnosticsKit/iTorahDiagnosticsKit.git", revision: "a4dbd03c618154c7cdbca90af11fd71bf4aa30a7"),
        .package(path: "Packages/KeyboardModules"),
        .package(path: "Packages/Voice"),
    ],
    targets: [
        .target(
            name: "NivActionSettingsUI",
            path: "Packages/NivActionSettingsUI/Sources/NivActionSettingsUI",
            swiftSettings: settings
        ),
        .target(
            name: "iikb",
            dependencies: [
                .product(name: "iTorahShortcutsKit", package: "iTorahShortcutsKit"),
                .product(name: "iTorahShortcutsActions", package: "iTorahShortcutsKit"),
                .product(name: "iTorahWindowActions", package: "iTorahShortcutsKit"),
                .product(name: "iTorahDiagnosticsKit", package: "iTorahDiagnosticsKit"),
                "NivActionSettingsUI",
                .product(name: "KeyboardEnglish", package: "KeyboardModules"),
                .product(name: "KeyboardStore", package: "KeyboardModules"),
                .product(name: "KeyboardUI", package: "KeyboardModules"),
                .product(name: "VoiceCore", package: "KeyboardModules"),
                .product(name: "VoiceCapture", package: "Voice"),
                .product(name: "VoiceModels", package: "Voice"),
            ] + (stage ? [.product(name: "FullKeyboard", package: "KeyboardModules")] : []),
            path: "App",
            exclude: [
                "AGENTS.md", "Voice/AGENTS.md", "Assets.xcassets", "Settings.bundle", "iikb.entitlements",
                "PrivacyInfo.xcprivacy",
            ],
            resources: [.process("he.lproj")],
            swiftSettings: settings + (stage ? [.define("STAGE")] : [])
        ),
        .target(
            name: "Keyboard",
            dependencies: [.product(name: "FullKeyboard", package: "KeyboardModules")],
            path: "Keyboard",
            exclude: ["Keyboard.entitlements", "PrivacyInfo.xcprivacy"],
            swiftSettings: settings,
            // The principal class is only named in Info.plist, so without -ObjC the linker strips it out of the appex.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-ObjC"])]
        ),
        .target(
            name: "Controls",
            path: "Controls",
            exclude: ["Controls.entitlements", "Info.plist", "Metadata.appintents"],
            swiftSettings: settings,
            // Nothing references the widget bundle's `main`, so without -u the linker leaves the whole control out.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]
        ),
    ]
)
