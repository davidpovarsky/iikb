// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NivActionSettingsUI",
    platforms: [.iOS(.v26)],
    products: [.library(name: "NivActionSettingsUI", targets: ["NivActionSettingsUI"])],
    targets: [
        .target(
            name: "NivActionSettingsUI",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
