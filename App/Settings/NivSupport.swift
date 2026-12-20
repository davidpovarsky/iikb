import Core
import FeedbackUI
import KeyboardStore
import SwiftUI

@MainActor
final class NivSupport: HostDiagnosticsAdapter {
    static let shared = NivSupport()
    let privacy: DiagnosticsPrivacy
    private let build: UInt32
    private var foreground: DiagnosticsPrivacy.Operation?

    init(delivery: DiagnosticTransport? = nil, environment: DiagnosticScope.Environment? = nil) {
        let number = UInt32(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        build = number
        #if DEBUG
            let local = DiagnosticScope.Environment.debug
        #else
            let local = DiagnosticScope.Environment.production
        #endif
        privacy = DiagnosticsPrivacy(scope: .init(application: .niv, environment: environment ?? local, build: number),
                                     delivery: environment == nil ? nil : delivery)
    }

    func enterForeground() {
        if foreground == nil { foreground = privacy.beginOperation(.application) }
    }

    func leaveForeground() {
        if let foreground { privacy.endOperation(foreground, as: .success) }
        foreground = nil
    }

    func readiness(available: Bool) {
        if let operation = privacy.beginOperation(.application) {
            privacy.endOperation(operation, as: available ? .success : .failure)
        }
    }

    func beginStorage() -> (@MainActor (Bool) -> Void)? {
        guard let operation = privacy.beginOperation(.database) else { return nil }
        return { [privacy] verified in
            privacy.endOperation(operation, as: verified ? .success : .failure)
        }
    }

    func snapshot() -> HostDiagnosticsSnapshot {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let pin = HostDiagnosticsSnapshot.SDKPin(sdk: .diagnosticsKit, revision: "29335fb9fc8cb86fb0b56ba21c62a9b1415963a5")
        let available = AppGroup.library != nil
        return .init(appGroup: available ? .available : .unavailable,
                     os: .init(major: UInt16(clamping: os.majorVersion), minor: UInt16(clamping: os.minorVersion),
                               patch: UInt16(clamping: os.patchVersion)),
                     build: build, sdkPins: [pin].compactMap { $0 }, errors: available ? [] : [.appGroupUnavailable])
    }
}

struct NivSupportControls: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DiagnosticsControls(privacy: NivSupport.shared.privacy, hostAdapter: NivSupport.shared,
                                reportIdentifier: "niv.support.report")
        }
    }
}
