import CoreFoundation
import CryptoKit
import Foundation
import XCTest

private struct NivABAction: Decodable {
    let actionID: String
    let kind: String
    let value: String
    let tokenIndex: Int
}

private struct NivABObservationPlan: Decodable {
    let eventID: String
    let actionID: String
    let when: String
    let tokenIndex: Int
    let mode: String
    let typedPrefix: String
    let target: String
}

private struct NivABFixture: Decodable {
    let schema: String
    let fixtureID: String
    let split: String
    let segmentID: String
    let domain: String
    let language: String
    let hebrewMode: String
    let expectedText: String
    let referenceKeystrokes: Int
    let plannedActions: [NivABAction]
    let plannedObservations: [NivABObservationPlan]
}

private struct NivABFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

@MainActor final class NivContinuousComparison: XCTestCase {
    private var records: [Data] = []
    private var common: [String: Any] = [:]
    private var actionCount = 0
    private var observationCount = 0
    private let captureBudgetNs: UInt64 = 1_500_000_000

    func testAppleContinuous() throws { try collect(keyboard: "apple") }
    func testNivContinuous() throws { try collect(keyboard: "niv") }

    private var nowNs: UInt64 { DispatchTime.now().uptimeNanoseconds }
    private var nowMs: UInt64 { UInt64(Date().timeIntervalSince1970 * 1000) }

    private func require(_ condition: Bool, _ reason: String) throws {
        if !condition { throw NivABFailure(reason) }
    }

    private func string(_ object: [String: Any], _ key: String) throws -> String {
        guard let value = object[key] as? String, !value.isEmpty else {
            throw NivABFailure("missing string: " + key)
        }
        return value
    }

    private func integer(_ object: [String: Any], _ key: String) throws -> UInt64 {
        guard let value = object[key] as? NSNumber,
            CFGetTypeID(value) != CFBooleanGetTypeID(),
            let parsed = UInt64(value.stringValue)
        else { throw NivABFailure("missing nonnegative integer: " + key) }
        return parsed
    }

    private func object(_ object: [String: Any], _ key: String) throws -> [String: Any] {
        guard let value = object[key] as? [String: Any] else {
            throw NivABFailure("missing object: " + key)
        }
        return value
    }

    private func boolean(_ object: [String: Any], _ key: String) throws -> Bool {
        guard let value = object[key] as? NSNumber,
            CFGetTypeID(value) == CFBooleanGetTypeID()
        else { throw NivABFailure("missing boolean: " + key) }
        return value.boolValue
    }

    private func digest(_ value: String, length: Int) -> Bool {
        value.count == length && value.allSatisfy { "0123456789abcdef".contains($0) }
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func input(_ name: String) throws -> Data {
        guard let value = ProcessInfo.processInfo.environment[name],
            let data = Data(base64Encoded: value), !data.isEmpty, data.count <= 1_048_576
        else { throw NivABFailure("missing or oversized base64 input: " + name) }
        return data
    }

    private func emit(_ row: [String: Any]) throws {
        var value = common
        value.merge(row) { _, new in new }
        value["schema"] = "niv-installed-ab/1"
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        records.append(data)
        print("NIV_AB_JSON|" + String(decoding: data, as: UTF8.self))
    }

    private func attachRecords() {
        var data = Data()
        for record in records {
            data.append(record)
            data.append(10)
        }
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.plain-text")
        attachment.name = "niv-installed-ab-" + (common["runID"] as? String ?? "failed") + ".jsonl"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func validate(
        fixture: NivABFixture, fixtureData: Data, preflight: [String: Any], keyboard: String
    ) throws {
        try require(fixture.schema == "niv-installed-ab-fixture/1", "wrong fixture schema")
        try require(["development", "confirmation"].contains(fixture.split), "unknown split")
        try require(["he", "en"].contains(fixture.language), "unsupported language")
        try require(["modern", "mixed", "torah", "english"].contains(fixture.domain), "unknown domain")
        try require(["modern", "mixed", "sacred", "off"].contains(fixture.hebrewMode), "unknown mode")
        try require(!fixture.plannedActions.isEmpty && !fixture.plannedObservations.isEmpty, "empty fixture")
        try require(fixture.referenceKeystrokes > 0, "missing frozen plain-typing baseline")
        try require(
            Set(fixture.plannedActions.map(\.actionID)).count == fixture.plannedActions.count, "duplicate action")
        try require(
            Set(fixture.plannedObservations.map(\.eventID)).count == fixture.plannedObservations.count,
            "duplicate observation")
        let actionIDs = Set(fixture.plannedActions.map(\.actionID))
        for action in fixture.plannedActions {
            try require(["key", "space", "delete", "pick"].contains(action.kind), "unknown action")
            try require(action.tokenIndex >= 0 && !action.actionID.isEmpty, "invalid action identity")
            if action.kind == "key" { try require(action.value.count == 1, "key must contain one grapheme") }
            if action.kind == "space" { try require(action.value == " ", "space payload mismatch") }
            if action.kind == "pick" { try require(!action.value.isEmpty, "empty candidate pick") }
        }
        for plan in fixture.plannedObservations {
            try require(actionIDs.contains(plan.actionID), "observation has unknown action")
            try require(["before", "after"].contains(plan.when), "invalid observation trigger")
            try require(["next", "prefix", "typo", "commit"].contains(plan.mode), "unknown observation mode")
            try require(plan.tokenIndex >= 0 && !plan.target.isEmpty, "invalid observation target")
            try require(
                plan.target.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
                "observation target must be one token")
            if plan.mode == "next" { try require(plan.typedPrefix.isEmpty, "next must have empty prefix") }
            if plan.mode == "prefix" || plan.mode == "typo" {
                try require(plan.target != plan.typedPrefix, "literal ambiguity in scored observation")
            }
        }
        try require(preflight["schema"] as? String == "niv-installed-ab-preflight/1", "wrong preflight schema")
        try require(preflight["status"] as? String == "verified", "unverified preflight")
        try require(preflight["keyboard"] as? String == keyboard, "wrong variant")
        try require(preflight["fixtureID"] as? String == fixture.fixtureID, "fixture ID mismatch")
        try require(preflight["fixtureSHA256"] as? String == sha256(fixtureData), "fixture hash mismatch")
        try require(preflight["language"] as? String == fixture.language, "language mismatch")
        try require(preflight["hebrewMode"] as? String == fixture.hebrewMode, "prediction mode mismatch")
        try require(try boolean(preflight, "isolatedSyntheticDevice"), "device not isolated")
        try require(try boolean(preflight, "containsPersonalData") == false, "personal data forbidden")
        for key in ["runID", "buildNumber", "osVersion", "osBuild", "hostInstanceID", "qaBundleIdentifier"] {
            _ = try string(preflight, key)
        }
        let phase = try string(preflight, "phase")
        try require(["cold", "warm"].contains(phase), "unknown phase")
        for key in ["sourceSHA"] {
            try require(digest(try string(preflight, key), length: 40), "invalid source SHA")
        }
        for key in ["appBinarySHA256", "hostAppBinarySHA256", "settingsEvidenceSHA256"] {
            try require(digest(try string(preflight, key), length: 64), "invalid evidence digest: " + key)
        }
        let role = try string(preflight, "sourceRole")
        try require(role == (keyboard == "niv" ? "niv-source" : "qa-harness-source"), "source role mismatch")
        try require(try boolean(preflight, "settingsVerified"), "settings not verified")
        let settings = try object(preflight, "settings")
        for key in ["autocorrection", "autocapitalization", "predictive", "cloudEnabled", "sessionLog"] {
            _ = try boolean(settings, key)
        }
        try require(settings["autocapitalization"] as? Bool == false, "autocapitalization must be off")
        try require(settings["predictive"] as? Bool == true, "prediction disabled")
        try require(settings["sessionLog"] as? Bool == false, "personal session logging must be off")
        let verifiedAt = try integer(preflight, "verifiedAtEpochMs")
        try require(verifiedAt <= nowMs && nowMs - verifiedAt <= 300_000, "preflight is stale")
        let shownAt = try integer(preflight, "hostKeyboardShownAtEpochMs")
        let focusAt = try integer(preflight, "hostFocusRequestedAtEpochMs")
        try require(focusAt > 0 && focusAt <= shownAt && shownAt <= verifiedAt, "keyboard appearance is unbound")
        let device = try string(preflight, "deviceUDID")
        try require(ProcessInfo.processInfo.environment["SIMULATOR_UDID"] == device, "wrong simulator")
        try require(try string(preflight, "deviceType").contains("iPad"), "requires dedicated iPad")
        if keyboard == "niv" {
            try require(
                digest(try string(preflight, "extensionBinarySHA256"), length: 64), "missing extension identity")
            let access = try object(preflight, "fullAccess")
            try require(try boolean(access, "verified"), "access receipt unverified")
            try require(try boolean(access, "fullAccess"), "Full Access off")
            try require(try boolean(access, "groupAvailable"), "App Group unavailable")
            try require(digest(try string(access, "receiptSHA256"), length: 64), "access receipt missing hash")
            let at = try integer(access, "atEpochMs")
            let appeared = try integer(access, "extensionAppearanceEpochMs")
            try require(
                appeared >= focusAt && at >= appeared && at <= verifiedAt, "access receipt is not from this appearance")
        } else {
            try require(preflight["fullAccess"] is NSNull, "Apple Full Access must be null")
        }
        let learning = try object(preflight, "learning")
        try require(learning["state"] as? String == phase, "learning phase mismatch")
        try require(try boolean(learning, "resetVerified"), "cold reset unverified")
        try require(digest(try string(learning, "resetEvidenceSHA256"), length: 64), "missing reset evidence")
        try require(try integer(learning, "resetAtEpochMs") <= focusAt, "reset occurred after field focus")
        if phase == "warm" {
            _ = try string(learning, "previousRunID")
            try require(learning["previousStatus"] as? String == "complete", "warm predecessor incomplete")
            try require(
                learning["previousFixtureSHA256"] as? String == sha256(fixtureData), "warm predecessor fixture mismatch"
            )
            try require(
                digest(try string(learning, "previousTerminalSHA256"), length: 64), "warm predecessor missing hash")
        }
        if try boolean(preflight, "defaultSelectionSemanticsVerified") {
            try require(
                digest(try string(preflight, "defaultSelectionEvidenceSHA256"), length: 64),
                "missing default semantics proof")
        }
    }

    private func fieldText(_ field: XCUIElement) throws -> String {
        let snapshot = try field.snapshot()
        guard let text = snapshot.value as? String else { throw NivABFailure("field text unavailable") }
        return text
    }

    private func validateHost(
        app: XCUIApplication, field: XCUIElement, preflight: [String: Any], fixture: NivABFixture
    ) throws {
        try require(app.state == .runningForeground, "prepared host is not foreground; no relaunch attempted")
        let status = app.staticTexts.matching(identifier: "qa.continuous.status").firstMatch
        let snapshot = try status.snapshot()
        guard let text = snapshot.value as? String,
            let value = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        else { throw NivABFailure("host receipt unavailable") }
        try require(value["schema"] as? String == "niv-installed-ab-host/1", "host schema mismatch")
        for key in ["runID", "hostInstanceID", "phase", "language", "hebrewMode", "fixtureID"] {
            try require(value[key] as? String == preflight[key] as? String, "host mismatch: " + key)
        }
        let settings = try object(preflight, "settings")
        try require(
            value["autocorrection"] as? Bool == settings["autocorrection"] as? Bool, "host autocorrection mismatch")
        try require(value["autocapitalization"] as? Bool == false, "host capitalization mismatch")
        try require(
            try integer(value, "keyboardShownAtEpochMs") == integer(preflight, "hostKeyboardShownAtEpochMs"),
            "host keyboard appearance changed")
        try require(
            try integer(value, "focusRequestedAtEpochMs") == integer(preflight, "hostFocusRequestedAtEpochMs"),
            "host focus request changed")
        try require(value["hasFirstResponder"] as? Bool == true, "field is not focused")
        try require(try fieldText(field).isEmpty, "prepared stream must start empty")
        let key = app.keys.matching(
            NSPredicate(
                format: "identifier == %@ OR label == %@", fixture.language == "he" ? "iikb.ש" : "iikb.a",
                fixture.language == "he" ? "ש" : "a")
        ).firstMatch
        try require(key.exists, "required language key missing")
        let hasNiv = app.keys.matching(identifier: fixture.language == "he" ? "iikb.ש" : "iikb.a").firstMatch.exists
        try require(hasNiv == (preflight["keyboard"] as? String == "niv"), "installed keyboard mismatch")
    }

    private func frame(_ rect: CGRect) -> [String: Double] {
        ["x": Double(rect.minX), "y": Double(rect.minY), "width": Double(rect.width), "height": Double(rect.height)]
    }

    private func walk(_ node: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        [node] + node.children.flatMap(walk)
    }

    private func captureBar(
        app: XCUIApplication, field: XCUIElement, keyboard: String, prefix: String,
        preflight: [String: Any], requestStart: UInt64
    ) throws -> [String: Any] {
        let root = try app.snapshot()
        let nodes = walk(root)
        guard let fieldNode = nodes.first(where: { $0.identifier == "qa.continuous.field" }),
            let observed = fieldNode.value as? String
        else { throw NivABFailure("field missing from the same AX snapshot") }
        var slots: [XCUIElementSnapshot] = []
        var structure: [String: Any] = [
            "kind": keyboard == "niv" ? "niv-known-slots" : "apple-prediction-buttons",
            "containerIdentifier": "", "containerRawLabel": "", "containerFrame": NSNull(),
            "buttonCount": 0, "nodes": [], "emptyBasis": NSNull(),
        ]
        func structuralNode(_ node: XCUIElementSnapshot, isSlot: Bool) -> [String: Any] {
            [
                "elementType": Int(node.elementType.rawValue), "identifier": node.identifier,
                "rawLabel": node.label, "frame": frame(node.frame), "enabled": node.isEnabled,
                "isCandidateSlot": isSlot,
            ]
        }
        func invalid(_ reason: String, status: String = "ambiguous") -> [String: Any] {
            [
                "startNs": requestStart, "endNs": nowNs, "observedField": observed,
                "captureStatus": status, "candidates": [], "defaultSelectedText": NSNull(),
                "barStructure": structure, "error": reason,
            ]
        }
        if keyboard == "niv" {
            let wanted = Set((0..<3).map { "iikb.suggestion." + String($0) })
            slots = nodes.filter { wanted.contains($0.identifier) }
            structure["containerIdentifier"] = "niv-known-three-slots"
            structure["buttonCount"] = slots.count
            structure["nodes"] = slots.map { structuralNode($0, isSlot: true) }
            guard slots.count == 3 && Set(slots.map(\.identifier)) == wanted else {
                return invalid("Niv suggestion slots unavailable or duplicated", status: "unavailable")
            }
            structure["containerFrame"] = frame(slots.dropFirst().reduce(slots[0].frame) { $0.union($1.frame) })
            guard slots.allSatisfy({ $0.frame.width > 0 && $0.frame.height > 0 }) else {
                return invalid("Niv bar is not visible", status: "unavailable")
            }
        } else {
            let containers = nodes.filter { $0.identifier == "Typing Predictions" || $0.label == "Typing Predictions" }
            guard containers.count == 1 else {
                structure["nodes"] = containers.map { structuralNode($0, isSlot: false) }
                return invalid("Apple prediction container unavailable or ambiguous", status: "unavailable")
            }
            let container = containers[0]
            let descendants = Array(walk(container).dropFirst())
            structure["containerIdentifier"] = container.identifier
            structure["containerRawLabel"] = container.label
            structure["containerFrame"] = frame(container.frame)
            structure["nodes"] = descendants.map { structuralNode($0, isSlot: $0.elementType == .button) }
            slots = descendants.filter { $0.elementType == .button }
            structure["buttonCount"] = slots.count
            guard container.frame.width > 0 && container.frame.height > 0 else {
                return invalid("Apple prediction container hidden", status: "unavailable")
            }
            guard (1...3).contains(slots.count) else {
                return invalid(
                    "Apple AX child structure does not prove candidate slots or an empty bar", status: "unavailable")
            }
            guard slots.allSatisfy({ $0.frame.width > 0 && $0.frame.height > 0 }) else {
                return invalid("Apple candidate frame unavailable", status: "unavailable")
            }
            let recognizedLabels = Set(slots.map(\.label).filter { !$0.isEmpty })
            if descendants.contains(where: {
                $0.elementType != .button && !$0.label.isEmpty && !recognizedLabels.contains($0.label)
            }) {
                return invalid("Apple nonbutton labels are not accounted for by recognized candidate slots")
            }
        }
        guard slots.allSatisfy({ !$0.label.isEmpty || !$0.isEnabled }) else {
            return invalid("blank enabled candidate slot does not prove an empty item")
        }
        if slots.allSatisfy({ $0.label.isEmpty && !$0.isEnabled }) {
            structure["emptyBasis"] = "recognized-disabled-empty-slots"
        }
        slots.sort {
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            return $0.identifier < $1.identifier
        }
        for index in slots.indices.dropFirst() {
            guard slots[index - 1].frame.minX < slots[index].frame.minX else {
                return invalid("candidate visual order is ambiguous")
            }
        }
        var candidates: [[String: Any]] = []
        for (index, node) in slots.enumerated() where !node.label.isEmpty {
            let raw = node.label
            var text = raw
            var kind = keyboard == "niv" ? "unknown" : "candidate"
            if raw.hasPrefix("“"), raw.hasSuffix("”"), raw.count >= 2 {
                let inner = String(raw.dropFirst().dropLast())
                if inner.precomposedStringWithCanonicalMapping == prefix.precomposedStringWithCanonicalMapping {
                    kind = "literal"
                    text = inner
                }
            }
            candidates.append([
                "text": text, "rawLabel": raw, "kind": kind, "identifier": node.identifier,
                "visualSlot": index, "frame": frame(node.frame), "rank": NSNull(),
                "selected": node.isSelected, "enabled": node.isEnabled,
            ])
        }
        let selected = candidates.filter {
            $0["selected"] as? Bool == true && $0["enabled"] as? Bool == true
                && $0["kind"] as? String != "literal"
        }
        let selectedIsDefault = preflight["defaultSelectionSemanticsVerified"] as? Bool == true
        let defaultText: Any =
            selectedIsDefault && selected.count == 1 ? (selected[0]["text"] as? String ?? "") as Any : NSNull()
        return [
            "startNs": requestStart, "endNs": nowNs, "observedField": observed,
            "captureStatus": "observed", "candidates": candidates,
            "defaultSelectedText": defaultText, "barStructure": structure,
        ]
    }

    private func stableKey(_ sample: [String: Any]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: [
                "observedField": sample["observedField"] ?? NSNull(),
                "candidates": sample["candidates"] ?? NSNull(),
                "defaultSelectedText": sample["defaultSelectedText"] ?? NSNull(),
                "barStructure": sample["barStructure"] ?? NSNull(),
            ], options: [.sortedKeys]
        )
    }

    private func observe(
        _ plan: NivABObservationPlan, app: XCUIApplication, field: XCUIElement,
        keyboard: String, preflight: [String: Any], inputStart: UInt64, inputEnd: UInt64,
        expectedField: String, inputCause: String
    ) throws {
        var row: [String: Any] = [
            "recordType": "observation", "eventID": plan.eventID, "actionID": plan.actionID,
            "when": plan.when, "tokenIndex": plan.tokenIndex, "mode": plan.mode,
            "target": plan.target, "typedPrefix": plan.typedPrefix,
            "inputStartNs": inputStart, "inputEndNs": inputEnd,
            "inputCause": inputCause,
            "captureStatus": "unavailable", "snapshotStartNs": NSNull(), "snapshotEndNs": NSNull(),
            "stableObservedAtNs": NSNull(), "observedField": expectedField, "candidates": [],
            "defaultSelectedText": NSNull(), "defaultSelectedProvenance": NSNull(),
            "barStructure": NSNull(), "windowStartNs": NSNull(), "windowDeadlineNs": NSNull(),
            "windowEndNs": NSNull(), "budgetNs": NSNull(), "overrunNs": NSNull(),
            "samples": [], "error": NSNull(),
        ]
        do {
            if plan.mode == "commit" {
                let began = nowNs
                let text = try fieldText(field)
                try require(text == expectedField, "field changed after commit without another action")
                row["snapshotStartNs"] = began
                row["snapshotEndNs"] = nowNs
                row["observedField"] = text
                row["captureStatus"] = "observed"
            } else {
                if plan.mode == "next" {
                    try require(
                        expectedField.isEmpty || expectedField.hasSuffix(" "),
                        "next observation is not at a word boundary")
                } else {
                    let currentToken = String(
                        expectedField.split(separator: " ", omittingEmptySubsequences: false).last ?? "")
                    try require(
                        currentToken.precomposedStringWithCanonicalMapping
                            == plan.typedPrefix.precomposedStringWithCanonicalMapping,
                        "current field token does not equal the declared typed prefix")
                }
                let windowStart = nowNs
                let deadline = windowStart + captureBudgetNs
                row["windowStartNs"] = windowStart
                row["windowDeadlineNs"] = deadline
                row["budgetNs"] = captureBudgetNs
                var samples: [[String: Any]] = []
                while true {
                    let requestStart = nowNs
                    if requestStart >= deadline { break }
                    let sample = try captureBar(
                        app: app, field: field, keyboard: keyboard, prefix: plan.typedPrefix, preflight: preflight,
                        requestStart: requestStart)
                    samples.append(sample)
                    row["samples"] = samples
                    row["barStructure"] = sample["barStructure"] ?? NSNull()
                    if sample["captureStatus"] as? String != "observed" {
                        row["captureStatus"] = sample["captureStatus"] ?? "unavailable"
                        row["windowEndNs"] = nowNs
                        throw NivABFailure(sample["error"] as? String ?? "unrecognized AX structure")
                    }
                    try require(
                        sample["observedField"] as? String == expectedField, "field changed during bar observation")
                }
                row["samples"] = samples
                row["windowEndNs"] = nowNs
                guard samples.count >= 2, let stable = samples.last else {
                    row["captureStatus"] = "unstable"
                    throw NivABFailure("fewer than two successful AX snapshots in the original 1500ms window")
                }
                let finalEnd = try integer(stable, "endNs")
                row["overrunNs"] = finalEnd > deadline ? finalEnd - deadline : 0
                guard finalEnd >= deadline else {
                    row["captureStatus"] = "unstable"
                    throw NivABFailure("AX sampling did not cover the observation window boundary")
                }
                let finalKey = try stableKey(stable)
                var suffixStart = samples.count - 1
                while suffixStart > 0 {
                    let priorKey = try stableKey(samples[suffixStart - 1])
                    if priorKey != finalKey { break }
                    suffixStart -= 1
                }
                guard suffixStart < samples.count - 1 else {
                    row["captureStatus"] = "unstable"
                    throw NivABFailure("final consecutive AX snapshots disagree after the full observation window")
                }
                row["stableObservedAtNs"] = samples[suffixStart]["endNs"] ?? NSNull()
                row["captureStatus"] = "observed"
                row["snapshotStartNs"] = samples.first?["startNs"] ?? NSNull()
                row["snapshotEndNs"] = stable["endNs"] ?? NSNull()
                row["observedField"] = stable["observedField"] ?? NSNull()
                row["candidates"] = stable["candidates"] ?? []
                row["defaultSelectedText"] = stable["defaultSelectedText"] ?? NSNull()
                row["barStructure"] = stable["barStructure"] ?? NSNull()
                if !(stable["defaultSelectedText"] is NSNull) {
                    row["defaultSelectedProvenance"] = [
                        "kind": "AX.isSelected-with-external-default-semantics-proof",
                        "evidenceSHA256": preflight["defaultSelectionEvidenceSHA256"] ?? NSNull(),
                    ]
                }
            }
            try emit(row)
            observationCount += 1
        } catch {
            row["error"] = String(describing: error)
            try emit(row)
            observationCount += 1
            throw error
        }
    }

    private func actionElement(
        _ action: NivABAction, app: XCUIApplication, keyboard: String
    ) throws -> XCUIElement {
        let query: XCUIElementQuery
        if action.kind == "pick" {
            if keyboard == "niv" {
                query = app.keys.matching(
                    NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "iikb.suggestion.", action.value))
            } else {
                query = app.otherElements["Typing Predictions"].buttons.matching(
                    NSPredicate(format: "label == %@", action.value))
            }
        } else if keyboard == "niv" {
            let suffix = action.kind == "space" ? "space" : action.kind == "delete" ? "delete" : action.value
            query = app.keys.matching(identifier: "iikb." + suffix)
        } else if action.kind == "space" {
            query = app.keys.matching(NSPredicate(format: "label == %@ OR label == %@", "space", " "))
        } else if action.kind == "delete" {
            query = app.keys.matching(NSPredicate(format: "label ==[c] %@", "delete"))
        } else {
            query = app.keys.matching(NSPredicate(format: "label ==[c] %@", action.value))
        }
        let matches = query.allElementsBoundByIndex.filter { $0.isHittable && $0.isEnabled }
        try require(matches.count == 1, "key or candidate unavailable/ambiguous: " + action.actionID)
        try require(matches[0].frame.width > 0 && matches[0].frame.height > 0, "empty action frame")
        return matches[0]
    }

    private func collect(keyboard: String) throws {
        continueAfterFailure = false
        records = []
        common = [:]
        actionCount = 0
        observationCount = 0
        var actualText = ""
        var expectedText = ""
        defer { attachRecords() }
        do {
            let fixtureData = try input("NIV_AB_FIXTURE_BASE64")
            let fixture = try JSONDecoder().decode(NivABFixture.self, from: fixtureData)
            guard
                let preflight = try JSONSerialization.jsonObject(with: input("NIV_AB_PREFLIGHT_BASE64"))
                    as? [String: Any]
            else {
                throw NivABFailure("invalid preflight JSON")
            }
            common = [
                "runID": preflight["runID"] ?? "unbound",
                "segmentID": fixture.segmentID,
                "phase": preflight["phase"] ?? "unbound",
            ]
            expectedText = fixture.expectedText
            try validate(fixture: fixture, fixtureData: fixtureData, preflight: preflight, keyboard: keyboard)
            let app = XCUIApplication(bundleIdentifier: try string(preflight, "qaBundleIdentifier"))
            let field = app.textViews.matching(identifier: "qa.continuous.field").firstMatch
            try validateHost(app: app, field: field, preflight: preflight, fixture: fixture)
            var header: [String: Any] = [
                "recordType": "header", "keyboard": keyboard, "fixtureID": fixture.fixtureID,
                "fixtureSHA256": sha256(fixtureData), "split": fixture.split, "domain": fixture.domain,
                "language": fixture.language, "hebrewMode": fixture.hebrewMode,
                "preflight": preflight, "settings": try object(preflight, "settings"),
                "ordering": [
                    "kind": "visual-left-to-right", "rankVerified": false,
                    "defaultSelectionSemanticsVerified": preflight["defaultSelectionSemanticsVerified"] as? Bool
                        == true,
                ],
                "plannedActionCount": fixture.plannedActions.count,
                "plannedObservationCount": fixture.plannedObservations.count,
                "referenceKeystrokes": fixture.referenceKeystrokes,
                "startedEpochMs": nowMs, "startedNs": nowNs,
                "latencyDefinition":
                    "Input-end to first snapshot end in the final identical AX suffix after sampling the full 1500ms start budget; final synchronous call may overrun and is reported. Interval-censored UI observation, not engine time; updates beyond this window remain unknown.",
            ]
            for key in [
                "sourceSHA", "sourceRole", "buildNumber", "appBinarySHA256", "extensionBinarySHA256",
                "hostAppBinarySHA256", "deviceUDID", "deviceType", "osVersion", "osBuild", "hostInstanceID",
            ] { header[key] = preflight[key] ?? NSNull() }
            try emit(header)
            let firstShot = XCTAttachment(screenshot: app.screenshot())
            firstShot.name = "niv-ab-installed-keyboard-before"
            firstShot.lifetime = .keepAlways
            add(firstShot)
            var lastInputStart = nowNs
            var lastInputEnd = lastInputStart
            for action in fixture.plannedActions {
                try require(app.state == .runningForeground, "host lost foreground")
                try require(try fieldText(field) == actualText, "field changed outside the planned action sequence")
                for plan in fixture.plannedObservations where plan.actionID == action.actionID && plan.when == "before"
                {
                    try observe(
                        plan, app: app, field: field, keyboard: keyboard, preflight: preflight,
                        inputStart: lastInputStart, inputEnd: lastInputEnd, expectedField: actualText,
                        inputCause: actionCount == 0 ? "initial" : "action")
                }
                let key = try actionElement(action, app: app, keyboard: keyboard)
                let before = actualText
                let keyFrame = key.frame
                let keyID = key.identifier
                let keyLabel = key.label
                lastInputStart = nowNs
                key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                lastInputEnd = nowNs
                actualText = try fieldText(field)
                try emit([
                    "recordType": "action", "actionID": action.actionID, "tokenIndex": action.tokenIndex,
                    "kind": action.kind, "value": action.value, "inputStartNs": lastInputStart,
                    "inputEndNs": lastInputEnd,
                    "beforeText": before, "afterText": actualText, "status": "performed",
                    "keyIdentifier": keyID, "keyLabel": keyLabel, "keyFrame": frame(keyFrame),
                    "pickedCandidate": action.kind == "pick" ? action.value as Any : NSNull(),
                ])
                actionCount += 1
                try require(before != actualText, "actual key tap did not change the host text")
                for plan in fixture.plannedObservations where plan.actionID == action.actionID && plan.when == "after" {
                    try observe(
                        plan, app: app, field: field, keyboard: keyboard, preflight: preflight,
                        inputStart: lastInputStart, inputEnd: lastInputEnd, expectedField: actualText,
                        inputCause: "action")
                }
            }
            try require(actionCount == fixture.plannedActions.count, "action coverage mismatch")
            try require(observationCount == fixture.plannedObservations.count, "observation coverage mismatch")
            try require(try fieldText(field) == actualText, "final field changed without a planned action")
            try emit([
                "recordType": "terminal", "status": "complete", "actionCount": actionCount,
                "observationCount": observationCount, "actualText": actualText, "expectedText": expectedText,
                "endedNs": nowNs, "error": NSNull(),
            ])
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "niv-ab-installed-keyboard-after"
            shot.lifetime = .keepAlways
            add(shot)
        } catch {
            try? emit([
                "recordType": "terminal", "status": "failed", "actionCount": actionCount,
                "observationCount": observationCount, "actualText": actualText, "expectedText": expectedText,
                "endedNs": nowNs, "error": String(describing: error),
            ])
            throw error
        }
    }
}
