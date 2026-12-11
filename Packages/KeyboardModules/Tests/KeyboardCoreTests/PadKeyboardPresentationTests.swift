import Foundation
import Testing

@testable import KeyboardCore

struct PadKeyboardPresentationTests {
    @Test func physicalPreferenceAndConnectionPolicy() throws {
        var settings = KeyboardSettings.initial
        #expect(!settings.showSuggestionsWithHardwareKeyboard)
        #expect(settings.hardwareKeyboardPresentation(connected: false) == .full)
        #expect(settings.hardwareKeyboardPresentation(connected: true) == .hidden)
        settings.showSuggestionsWithHardwareKeyboard = true
        #expect(settings.hardwareKeyboardPresentation(connected: false) == .full)
        #expect(settings.hardwareKeyboardPresentation(connected: true) == .suggestions)
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.showSuggestionsWithHardwareKeyboard)
        #expect(decoded.padKeyboardPresentation == .automatic)
        settings.showSuggestionsWithHardwareKeyboard = false
        let disabled = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(!disabled.showSuggestionsWithHardwareKeyboard)
        #expect(disabled.hardwareKeyboardPresentation(connected: true) == .hidden)
    }

    @Test func legacyForcedCompactPreferenceNeverHidesKeysWithoutHardware() throws {
        let initial = try JSONEncoder().encode(KeyboardSettings.initial)
        var object = try #require(JSONSerialization.jsonObject(with: initial) as? [String: Any])
        for raw in ["full", "automatic", "suggestionsOnly"] {
            object["padPresentation"] = raw
            let old = try JSONSerialization.data(withJSONObject: object)
            var decoded = try JSONDecoder().decode(KeyboardSettings.self, from: old)
            #expect(decoded.showSuggestionsWithHardwareKeyboard == (raw != "full"))
            #expect(decoded.hardwareKeyboardPresentation(connected: false) == .full)
            #expect(decoded.hardwareKeyboardPresentation(connected: true) == (raw == "full" ? .hidden : .suggestions))
            decoded.padKeyboardPresentation = .suggestionsOnly
            #expect(decoded.padKeyboardPresentation == .automatic)
        }
    }
}
