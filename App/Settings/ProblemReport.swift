#if canImport(FeedbackUI)
    import Core
    import FeedbackUI
    import Foundation
    import KeyboardStore
    import SwiftUI

    /// About's way into the shared kit's report: read once, shown in full, and shared only by the person.
    struct ProblemReportBox: View {
        @State private var isShown = false

        var body: some View {
            Box(
                footer:
                    "Shows a short report on the state of Niv, which you can share. It has nothing you typed, and Niv never sends it on its own."
            ) {
                ActionRow(title: "Report a Problem", symbol: "exclamationmark.bubble") { isShown = true }
                    .accessibilityIdentifier("iikb.about.report")
            }
            .sheet(isPresented: $isShown) { ProblemReport() }
        }
    }

    private struct ProblemReport: View {
        @State private var privacy = DiagnosticsPrivacy(
            scope: DiagnosticScope(application: .niv, environment: .testFlight, build: ProblemReportSource.build))
        @State private var source = ProblemReportSource()

        var body: some View {
            HostReportView(
                privacy: privacy, hostAdapter: source, wording: .plainKeyboard,
                colors: HostReportColors(background: .appPage, tint: .blue, rowBackground: .appCard),
                fileName: "Niv-report.json")
        }
    }

    /// Everything the report can hold about Niv: versions, two switches and counts. The kit has no field for text.
    final class ProblemReportSource: HostDiagnosticsAdapter {
        typealias Snapshot = HostDiagnosticsSnapshot

        static var build: UInt32 { UInt32(info("CFBundleVersion")) ?? 0 }

        private static func info(_ key: String) -> String {
            Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        }

        func snapshot() -> Snapshot {
            let status = AppStatus.shared
            status.refresh()
            let system = ProcessInfo.processInfo.operatingSystemVersion
            let kit = Snapshot.SDKPin(sdk: .diagnosticsKit, revision: Self.info("DiagnosticsRevision"))
            return Snapshot(
                push: .unavailable, smcp: .unavailable,
                appGroup: status.groupAvailable ? .available : .unavailable,
                os: Snapshot.OSVersion(
                    major: UInt16(clamping: system.majorVersion), minor: UInt16(clamping: system.minorVersion),
                    patch: UInt16(clamping: system.patchVersion)),
                build: Self.build, sdkPins: kit.map { [$0] } ?? [],
                errors: status.groupAvailable ? [] : [.appGroupUnavailable],
                appVersion: Self.version(Self.info("CFBundleShortVersionString")), keyboard: Self.keyboard(status))
        }

        private static func version(_ text: String) -> Snapshot.OSVersion? {
            let parts = text.split(separator: ".").map { UInt16($0) }
            guard let major = parts.first ?? nil else { return nil }
            return Snapshot.OSVersion(
                major: major, minor: (parts.count > 1 ? parts[1] : 0) ?? 0,
                patch: (parts.count > 2 ? parts[2] : 0) ?? 0)
        }

        private static func keyboard(_ status: AppStatus) -> Snapshot.KeyboardStatus {
            // Without Full Access the keyboard can't write its log, so an empty one says nothing.
            let counts = status.fullAccess ? KeyboardHealthLog.faults() : nil
            return Snapshot.KeyboardStatus(
                added: status.isAdded ? .on : .unknown,
                fullAccess: status.accessObserved ? (status.fullAccess ? .on : .off) : .unknown,
                faults: counts.map { counts in
                    Snapshot.KeyboardStatus.Faults(
                        stalls: counts[.stall, default: 0], memoryWarnings: counts[.memoryWarning, default: 0],
                        unexpectedEnds: counts[.unexpectedEnd, default: 0], stuckKeys: counts[.stuckKey, default: 0],
                        lostDictations: counts[.lostDictation, default: 0])
                })
        }
    }
#endif
