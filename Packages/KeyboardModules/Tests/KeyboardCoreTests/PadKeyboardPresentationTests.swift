import Foundation
import Testing
@testable import KeyboardCore

struct PadKeyboardPresentationTests {
    @Test func defaultAndSavedModes() throws {
        let settings = KeyboardSettings.initial
        #expect(settings.padKeyboardPresentation == .full)
        for mode in PadKeyboardPresentation.allCases {
            var picked = settings
            picked.padKeyboardPresentation = mode
            let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(picked))
            #expect(decoded.padKeyboardPresentation == mode)
        }
        #expect(try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings)).padKeyboardPresentation == .full)
    }

    @Test func connectionAndManualOverride() {
        #expect(!PadKeyboardPresentation.full.isCompact(hardwareConnected: true))
        #expect(PadKeyboardPresentation.suggestionsOnly.isCompact(hardwareConnected: false))
        #expect(PadKeyboardPresentation.automatic.isCompact(hardwareConnected: true))
        #expect(!PadKeyboardPresentation.automatic.isCompact(hardwareConnected: false))
    }
}
