// swift-tools-version: 6.2
import PackageDescription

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
    ],
    dependencies: [
        .package(path: "Packages/KeyboardModules"),
        .package(path: "Packages/Voice"),
    ],
    targets: [
        .target(
            name: "iikb",
            dependencies: [
                .product(name: "KeyboardEnglish", package: "KeyboardModules"),
                .product(name: "KeyboardStore", package: "KeyboardModules"),
                .product(name: "KeyboardUI", package: "KeyboardModules"),
                .product(name: "VoiceCore", package: "KeyboardModules"),
                .product(name: "VoiceCapture", package: "Voice"),
                .product(name: "VoiceModels", package: "Voice"),
            ],
            path: "App",
            exclude: [
                "AGENTS.md", "Voice/AGENTS.md", "Assets.xcassets", "Settings.bundle", "iikb.entitlements",
                "PrivacyInfo.xcprivacy",
            ],
            resources: [.process("he.lproj")],
            swiftSettings: settings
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
