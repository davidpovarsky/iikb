// GENERATED from iTorahShortcutsKit/HostIntegration/WindowActions.swift.template
#if os(iOS) && !targetEnvironment(macCatalyst)
import AppIntents
import Foundation
import iTorahWindowActions

@available(iOS 26, *)
nonisolated enum WindowPosition: String, AppEnum {
    case fullScreen, center, left, right, upper, lower, upperLeft, upperRight, lowerLeft, lowerRight

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Physical Position"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .fullScreen: "Full Screen", .center: "Center", .left: "Left", .right: "Right",
        .upper: "Upper", .lower: "Lower", .upperLeft: "Upper Left", .upperRight: "Upper Right",
        .lowerLeft: "Lower Left", .lowerRight: "Lower Right"
    ]
}

@available(iOS 26, *)
nonisolated enum WindowLayout: String, AppEnum {
    case fullScreen, leftHalf, rightHalf, upperHalf, lowerHalf, leftThird, middleThird, rightThird
    case upperLeftQuarter, upperRightQuarter, lowerLeftQuarter, lowerRightQuarter

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Window Layout"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .fullScreen: "Full Screen", .leftHalf: "Left Half", .rightHalf: "Right Half",
        .upperHalf: "Upper Half", .lowerHalf: "Lower Half",
        .leftThird: "Left Third", .middleThird: "Middle Third", .rightThird: "Right Third",
        .upperLeftQuarter: "Upper Left Quarter", .upperRightQuarter: "Upper Right Quarter",
        .lowerLeftQuarter: "Lower Left Quarter", .lowerRightQuarter: "Lower Right Quarter"
    ]
}

@available(iOS 26, *)
nonisolated enum WindowFreshness: String, AppEnum {
    case live, stale, unavailable, ambiguous, unsupported

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Freshness"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .live: "Live", .stale: "Stale", .unavailable: "Unavailable",
        .ambiguous: "Choose a Window", .unsupported: "Unsupported"
    ]
}

@available(iOS 26, *)
nonisolated struct AppWindowLocationResult: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "App Window Location"

    private let reading: AppWindowReading

    @ComputedProperty(title: "Physical Position") var position: WindowPosition? {
        reading.geometry.flatMap { WindowPosition(rawValue: $0.position.rawValue) }
    }
    @ComputedProperty(title: "Window Layout") var layout: WindowLayout? {
        reading.geometry?.layout.flatMap { WindowLayout(rawValue: $0.rawValue) }
    }
    @ComputedProperty(title: "Suggested Opposite Side") var suggestedOppositeSide: WindowPosition? {
        reading.geometry?.position.suggestedOppositeSide.flatMap { WindowPosition(rawValue: $0.rawValue) }
    }
    @ComputedProperty(title: "Open App Windowing Format") var openAppWindowingFormat: String? {
        reading.freshness == .live ? reading.geometry?.layout?.openAppPreset : nil
    }
    @ComputedProperty(title: "Freshness") var freshness: WindowFreshness {
        WindowFreshness(rawValue: reading.freshness.rawValue) ?? .unavailable
    }
    @ComputedProperty(title: "Window ID") var windowID: String? { reading.geometry?.windowID }
    @ComputedProperty(title: "Measured At") var measuredAt: Date? { reading.geometry?.measuredAt }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: position.flatMap { WindowPosition.caseDisplayRepresentations[$0]?.title }
            ?? WindowFreshness.caseDisplayRepresentations[freshness]?.title ?? "Unavailable")
    }

    init() { self.init(AppWindowReading(freshness: .unavailable)) }

    init(_ reading: AppWindowReading) { self.reading = reading }
}

@available(iOS 26, *)
nonisolated struct AppWindowDetailsResult: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "App Window Details"

    private let location: AppWindowLocationResult
    private let geometry: AppWindowGeometry?

    @ComputedProperty(title: "Physical Position") var position: WindowPosition? { location.position }
    @ComputedProperty(title: "Window Layout") var layout: WindowLayout? { location.layout }
    @ComputedProperty(title: "Suggested Opposite Side") var suggestedOppositeSide: WindowPosition? {
        location.suggestedOppositeSide
    }
    @ComputedProperty(title: "Open App Windowing Format") var openAppWindowingFormat: String? {
        location.openAppWindowingFormat
    }
    @ComputedProperty(title: "Freshness") var freshness: WindowFreshness { location.freshness }
    @ComputedProperty(title: "Window ID") var windowID: String? { location.windowID }
    @ComputedProperty(title: "Measured At") var measuredAt: Date? { location.measuredAt }
    @ComputedProperty(title: "X (points)") var x: Double? {
        geometry.map { Double($0.frame.minX - $0.display.minX) }
    }
    @ComputedProperty(title: "Y (points)") var y: Double? {
        geometry.map { Double($0.frame.minY - $0.display.minY) }
    }
    @ComputedProperty(title: "Width (points)") var width: Double? { geometry.map { Double($0.frame.width) } }
    @ComputedProperty(title: "Height (points)") var height: Double? { geometry.map { Double($0.frame.height) } }
    @ComputedProperty(title: "Display Width (points)") var displayWidth: Double? {
        geometry.map { Double($0.display.width) }
    }
    @ComputedProperty(title: "Display Height (points)") var displayHeight: Double? {
        geometry.map { Double($0.display.height) }
    }
    @ComputedProperty(title: "Display Percentage") var displayPercentage: Double? { geometry?.displayPercentage }

    var displayRepresentation: DisplayRepresentation { location.displayRepresentation }

    init() { self.init(AppWindowReading(freshness: .unavailable)) }

    init(_ reading: AppWindowReading) {
        location = AppWindowLocationResult(reading)
        geometry = reading.geometry
    }
}

@available(iOS 26, *)
struct GetAppWindowLocation: AppIntent {
    static let title: LocalizedStringResource = "Get App Window Location"
    static let supportedModes: IntentModes = .background

    @available(iOS 27, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Window ID") var windowID: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Get App Window Location") { \.$windowID }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AppWindowLocationResult> {
        .result(value: AppWindowLocationResult(AppWindowMonitor.shared.read(windowID: windowID)))
    }
}

@available(iOS 26, *)
struct GetAppWindowDetails: AppIntent {
    static let title: LocalizedStringResource = "Get App Window Details"
    static let supportedModes: IntentModes = .background

    @available(iOS 27, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Window ID") var windowID: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Get App Window Details") { \.$windowID }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AppWindowDetailsResult> {
        .result(value: AppWindowDetailsResult(AppWindowMonitor.shared.read(windowID: windowID)))
    }
}
#endif
