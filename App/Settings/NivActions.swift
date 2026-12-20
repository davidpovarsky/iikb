#if canImport(iTorahShortcutsActions) && canImport(iTorahShortcutsKit)
import AppIntents
import Foundation
import KeyboardCore
import KeyboardStore
import SwiftUI
import UserNotifications
import iTorahShortcutsActions
import iTorahShortcutsKit

nonisolated enum NivMenuAction: String, AppEnum, CaseIterable, Sendable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Niv Action"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .snippet: "Add Snippet", .quicklink: "Add Quicklink"
    ]

    case snippet = "niv.add.snippet"
    case quicklink = "niv.add.quicklink"

    var title: String {
        switch self {
        case .snippet: String(localized: "Add Snippet")
        case .quicklink: String(localized: "Add Quicklink")
        }
    }
}

@MainActor
enum NivRequests {
    static let preference = "niv.local.shortcuts"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: preference) }

    static func catalog() throws -> [NativePickerRecord] {
        let items = NivMenuAction.allCases.map { ["id": $0.rawValue, "title": $0.title] }
        return try PickerEngine.mixed(String(decoding: JSONEncoder().encode(items), as: UTF8.self))
    }

    @available(iOS 27.0, *)
    static func enqueue(_ kind: NivMenuAction) async throws -> NivRequest {
        guard enabled, try catalog().contains(where: { $0.originalID == kind.rawValue }) else {
            throw BridgeFailure.invalidRequest
        }
        let bridge = iTorahBridge.shared
        if await bridge.authorizationStatus() == .notDetermined {
            guard try await bridge.requestAuthorization() else { throw BridgeFailure.permission }
        }
        guard enabled else { throw BridgeFailure.permission }
        let row = try await bridge.submit(.init(action: kind.rawValue, title: kind.title, expiresAfter: 300)) {
            EntityIdentifier(for: NivRequest.self, identifier: $0)
        }
        return NivRequest(row)
    }

    static func read(_ id: String) async throws -> BridgeRequest {
        let prefix = "com.itorah.shortcuts.trigger."
        guard enabled, id.hasPrefix(prefix), let uuid = UUID(uuidString: String(id.dropFirst(prefix.count))),
              id == prefix + uuid.uuidString else { throw BridgeFailure.invalidRequest }
        let row = try await iTorahBridge.shared.request(id)
        guard row.id == id, row.sourceApp == Bundle.main.bundleIdentifier,
              NivMenuAction(rawValue: row.action) != nil, row.shortcutRoute == nil, enabled
        else { throw BridgeFailure.invalidRequest }
        return row
    }

    static func validate(kind: NivMenuAction, name: String, value: String) throws {
        guard enabled, try catalog().contains(where: { $0.originalID == kind.rawValue }),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.isEmpty, name.utf8.count <= 256, value.utf8.count <= 8192 else {
            throw BridgeFailure.invalidInput
        }
        if kind == .quicklink {
            guard let url = URL(string: value), url.scheme == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil else { throw BridgeFailure.invalidInput }
        }
    }

    static func save(kind: NivMenuAction, name: String, value: String) throws {
        try validate(kind: kind, name: name, value: value)
        let model = SettingsModel.shared
        switch kind {
        case .snippet:
            let item = Snippet(name: name, text: value)
            model.keep(item)
            guard SnippetStore.snippets().contains(item) else { throw BridgeFailure.invalidState }
        case .quicklink:
            let item = Quicklink(name: name, link: value)
            model.keep(item)
            guard SnippetStore.quicklinks().contains(item) else { throw BridgeFailure.invalidState }
        }
    }
}

struct NivActionsPanel: View {
    @AppStorage(NivRequests.preference) private var enabled = false
    @State private var records: [NativePickerRecord] = []
    @State private var status: String?
    @State private var sending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Allow Shortcut Requests", isOn: $enabled)
                .accessibilityIdentifier("niv.actions.allow")
            if #available(iOS 27.0, *), enabled {
                ForEach(records, id: \.originalID) { record in
                    Button(record.title) {
                        guard let kind = NivMenuAction(rawValue: record.originalID) else { return }
                        sending = true
                        status = nil
                        Task {
                            defer { sending = false }
                            do {
                                _ = try await NivRequests.enqueue(kind)
                                status = LabL10n.text("Request Scheduled")
                            } catch { status = LabL10n.text("Request Unavailable") }
                        }
                    }
                    .accessibilityIdentifier(record.originalID)
                    .disabled(sending)
                }
                if let status { Text(status) }
            }
        }
        .task(id: enabled) {
            status = nil
            do { records = enabled ? try NivRequests.catalog() : [] }
            catch { records = []; status = LabL10n.text("Request Unavailable") }
        }
    }
}

@available(iOS 27.0, *)
nonisolated struct NivRequest: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Niv Request"
    static let defaultQuery = NivRequestQuery()
    let id: String
    private let storedAction: String
    @ComputedProperty(title: "Action") var action: String { storedAction }
    private let storedStatus: String
    @ComputedProperty(title: "Status") var status: String { storedStatus }
    private let storedSaved: Bool?
    @ComputedProperty(title: "Saved") var saved: Bool? { storedSaved }
    var displayRepresentation: DisplayRepresentation { .init(title: "\(action)", subtitle: "\(status)") }

    init(_ row: BridgeRequest) {
        id = row.id
        storedAction = row.action
        storedStatus = row.status
        storedSaved = row.result?.boolean
    }
}

@available(iOS 27.0, *)
nonisolated struct NivRequestQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [NivRequest] {
        var results: [NivRequest] = []
        for id in identifiers {
            if let row = try? await NivRequests.read(id) { results.append(NivRequest(row)) }
        }
        return results
    }
}

@available(iOS 27.0, *)
struct NivSaveIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Niv Request"
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Request", inputConnectionBehavior: .connectToPreviousIntentResult) var request: NivRequest
    @Parameter(title: "Name") var name: String
    @Parameter(title: "Value") var value: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<NivRequest> {
        let row = try await NivRequests.read(request.id)
        guard row.status == "scheduled", row.expiresAt > Date(), let kind = NivMenuAction(rawValue: row.action)
        else { throw BridgeFailure.invalidRequest }
        try NivRequests.validate(kind: kind, name: name, value: value)
        try await requestConfirmation(dialog: "\(kind.title): \(name)\n\(value)")
        try Task.checkCancellation()
        guard NivRequests.enabled else { throw BridgeFailure.permission }
        let bridge = iTorahBridge.shared
        let claimed = try await bridge.receive(id: row.id, remove: true)
        do {
            try Task.checkCancellation()
            guard NivRequests.enabled, claimed.id == row.id, claimed.action == row.action, claimed.expiresAt > Date()
            else { throw BridgeFailure.invalidRequest }
            try NivRequests.save(kind: kind, name: name, value: value)
        } catch {
            _ = try? await bridge.fail(id: row.id, reason: "Not saved")
            throw error
        }
        var result = BridgePayload()
        result.boolean = true
        return .result(value: NivRequest(try await bridge.complete(id: row.id, payload: result)))
    }
}
struct NivAddItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Niv"
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Action") var kind: NivMenuAction
    @Parameter(title: "Name") var name: String
    @Parameter(title: "Value") var value: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        try NivRequests.validate(kind: kind, name: name, value: value)
        try await requestConfirmation(dialog: "\(kind.title): \(name)\n\(value)")
        try Task.checkCancellation()
        try NivRequests.save(kind: kind, name: name, value: value)
        return .result(value: true)
    }
}
#endif
