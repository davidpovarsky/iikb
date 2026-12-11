// swift-tools-version: 6.2
import Foundation
import PackageDescription

/// The app's stage (the root Package.swift) draws FullKeyboard through its `STAGE` hook.
let stage = ProcessInfo.processInfo.environment["IIKB_STAGE"] != nil

let shipped: [SwiftSetting] = [.treatAllWarnings(as: .error)]
let onMain: [SwiftSetting] = shipped + [.defaultIsolation(MainActor.self)]
let voice: [SwiftSetting] =
    onMain + [
        .enableUpcomingFeature("NonisolatedNonsendingByDefault"), .enableUpcomingFeature("InferIsolatedConformances"),
    ]

let package = Package(
    name: "KeyboardModules",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "KeyboardCore", targets: ["KeyboardCore"]),
        .library(name: "KeyboardEnglish", targets: ["KeyboardEnglish"]),
        .library(name: "KeyboardStore", targets: ["KeyboardStore"]),
        .library(name: "KeyboardUI", targets: ["KeyboardUI"]),
        .library(name: "FullKeyboard", targets: ["FullKeyboard"]),
        .library(name: "VoiceCore", targets: ["VoiceCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3", traits: [])
    ],
    targets: [
        .target(name: "KeyboardCore", exclude: ["AGENTS.md"], swiftSettings: shipped),
        .target(name: "KeyboardArbiter"),
        .target(
            name: "NivLatinIME", path: "Vendor/NivLatinIME",
            exclude: ["NOTICE-LatinIME", "NOTICE-nativehelper", "PORT-PROVENANCE.json", "sources.txt", "tools"],
            sources: ["NivLatinIME.cpp", "src"], publicHeadersPath: "include",
            cxxSettings: [.define("HOST_TOOL"), .headerSearchPath("src"), .headerSearchPath("compat")]),

        .target(
            name: "NivKenLM", path: "Vendor/NivKenLM",
            exclude: [
                "LICENSE", "COPYING", "COPYING.3", "COPYING.LESSER.3", "LICENSE-double-conversion", "UPSTREAM.json",
                "src/util/usage.cc",
            ],
            sources: ["NivKenLM.cpp", "src"], publicHeadersPath: "include",
            cxxSettings: [
                .define("KENLM_MAX_ORDER", to: "6"), .define("_LIBCPP_ENABLE_CXX17_REMOVED_UNARY_BINARY_FUNCTION"),
                .headerSearchPath("src"),
            ]),
        .target(
            name: "NivSymSpellSwift", path: "Vendor/NivSymSpellSwift",
            exclude: ["LICENSE", "UPSTREAM.json"], swiftSettings: [.swiftLanguageMode(.v5)]),

        .target(
            name: "KeyboardEnglish", dependencies: ["KeyboardCore"],
            exclude: ["AGENTS.md", "Resources/LEXICON-LICENSE", "Resources/NETWORK-LICENSE"],
            resources: [
                .copy("Resources/en.lexicon"), .copy("Resources/en.network"), .copy("Resources/en.swipe"),
                .copy("Resources/SWIPE-LICENSE"), .copy("Resources/emoji.txt"), .copy("Resources/emoji-search.txt"),
            ], swiftSettings: shipped),
        .target(
            name: "KeyboardStore",
            dependencies: ["KeyboardCore", "KeyboardEnglish", "NivLatinIME", "NivKenLM", "NivSymSpellSwift"],
            exclude: ["AGENTS.md"],
            resources: [.copy("Resources/Keys"), .copy("Resources/Languages")], swiftSettings: onMain),
        .target(
            name: "KeyboardUI", dependencies: ["KeyboardCore", "KeyboardEnglish"], exclude: ["AGENTS.md"],
            resources: [.process("Resources")], swiftSettings: onMain),
        .target(
            name: "FullKeyboard",
            dependencies: [
                "KeyboardCore", "KeyboardEnglish", "KeyboardStore", "KeyboardUI", "KeyboardArbiter", "VoiceCore",
            ],
            exclude: ["AGENTS.md"], resources: [.copy("Resources/Keys"), .copy("Resources/fields.json")],
            swiftSettings: onMain + (stage ? [.define("STAGE")] : [])),
        .target(
            name: "VoiceCore",
            dependencies: [
                "KeyboardCore", "KeyboardEnglish", "KeyboardStore", .product(name: "FluidAudio", package: "FluidAudio"),
            ],
            exclude: ["AGENTS.md"], swiftSettings: voice),
        .target(
            name: "MinimalKeyboard", dependencies: ["KeyboardCore", "KeyboardEnglish", "KeyboardUI"],
            path: "Examples/MinimalKeyboard"),
        .executableTarget(name: "LexiconBuilder", dependencies: ["KeyboardCore"], path: "Tools/LexiconBuilder"),
        .executableTarget(name: "NetworkBuilder", dependencies: ["KeyboardCore"], path: "Tools/NetworkBuilder"),
        .executableTarget(name: "SwipeBuilder", dependencies: ["KeyboardCore"], path: "Tools/SwipeBuilder"),
        .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"], exclude: ["Languages", "Sessions"]),
        .testTarget(
            name: "KeyboardUITests",
            dependencies: ["KeyboardEnglish", "KeyboardStore", "KeyboardUI", "FullKeyboard", "VoiceCore"],
            resources: [
                .copy("phrases.txt"), .copy("phrases.es.txt"), .copy("phrases.fr.txt"), .copy("phrases.de.txt"),
                .copy("phrases.pt.txt"), .copy("phrases.it.txt"), .copy("phrases.sv.txt"), .copy("chat.txt"),
                .copy("klipy.json"),
            ]),
    ],
    cxxLanguageStandard: .cxx17
)
