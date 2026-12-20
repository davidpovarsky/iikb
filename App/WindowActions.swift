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

    @Property(title: "Physical Position") var position: WindowPosition?
    @Property(title: "Window Layout") var layout: WindowLayout?
    @Property(title: "Suggested Opposite Side") var suggestedOppositeSide: WindowPosition?
    @Property(title: "Open App Windowing Format") var openAppWindowingFormat: String?
    @Property(title: "Freshness") var freshness: WindowFreshness
    @Property(title: "Window ID") var windowID: String?
    @Property(title: "Measured At") var measuredAt: Date?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: position.flatMap { WindowPosition.caseDisplayRepresentations[$0]?.title }
            ?? WindowFreshness.caseDisplayRepresentations[freshness]?.title ?? "Unavailable")
    }

    init() { self.init(AppWindowReading(freshness: .unavailable)) }

    init(_ reading: AppWindowReading) {
        let geometry = reading.geometry
        position = geometry.flatMap { WindowPosition(rawValue: $0.position.rawValue) }
        layout = geometry?.layout.flatMap { WindowLayout(rawValue: $0.rawValue) }
        suggestedOppositeSide = geometry?.position.suggestedOppositeSide.flatMap { WindowPosition(rawValue: $0.rawValue) }
        if reading.freshness == .live {
            openAppWindowingFormat = geometry?.layout?.openAppPreset
        }
        freshness = WindowFreshness(rawValue: reading.freshness.rawValue) ?? .unavailable
        windowID = geometry?.windowID
        measuredAt = geometry?.measuredAt
    }
}

@available(iOS 26, *)
nonisolated struct AppWindowDetailsResult: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "App Window Details"

    @Property(title: "Physical Position") var position: WindowPosition?
    @Property(title: "Window Layout") var layout: WindowLayout?
    @Property(title: "Suggested Opposite Side") var suggestedOppositeSide: WindowPosition?
    @Property(title: "Open App Windowing Format") var openAppWindowingFormat: String?
    @Property(title: "Freshness") var freshness: WindowFreshness
    @Property(title: "Window ID") var windowID: String?
    @Property(title: "Measured At") var measuredAt: Date?
    @Property(title: "X (points)") var x: Double?
    @Property(title: "Y (points)") var y: Double?
    @Property(title: "Width (points)") var width: Double?
    @Property(title: "Height (points)") var height: Double?
    @Property(title: "Display Width (points)") var displayWidth: Double?
    @Property(title: "Display Height (points)") var displayHeight: Double?
    @Property(title: "Display Percentage") var displayPercentage: Double?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: position.flatMap { WindowPosition.caseDisplayRepresentations[$0]?.title }
            ?? WindowFreshness.caseDisplayRepresentations[freshness]?.title ?? "Unavailable")
    }

    init() { self.init(AppWindowReading(freshness: .unavailable)) }

    init(_ reading: AppWindowReading) {
        let location = AppWindowLocationResult(reading)
        position = location.position
        layout = location.layout
        suggestedOppositeSide = location.suggestedOppositeSide
        openAppWindowingFormat = location.openAppWindowingFormat
        freshness = location.freshness
        windowID = location.windowID
        measuredAt = location.measuredAt
        if let geometry = reading.geometry {
            x = Double(geometry.frame.minX - geometry.display.minX)
            y = Double(geometry.frame.minY - geometry.display.minY)
            width = Double(geometry.frame.width)
            height = Double(geometry.frame.height)
            displayWidth = Double(geometry.display.width)
            displayHeight = Double(geometry.display.height)
            displayPercentage = geometry.displayPercentage
        }
    }
}

@available(iOS 26, *)
nonisolated struct GetAppWindowLocation: AppIntent {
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
nonisolated struct GetAppWindowDetails: AppIntent {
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
