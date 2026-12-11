import Foundation
import KeyboardStore
import Testing

@MainActor
struct DictationRequestTests {
    @Test func theLinkCarriesTheAppToGoBackTo() {
        let request = Dictation.Request(host: "ph.telegra.Telegraph")
        #expect(request.url.absoluteString == "niv://dictate?host=ph.telegra.Telegraph")
        #expect(Dictation.Request(request.url) == request)
    }

    @Test func aLinkWithoutAnAppStillDictates() {
        #expect(Dictation.Request(host: nil).url.absoluteString == "niv://dictate")
        #expect(Dictation.Request(URL(string: "iikb://dictate")!) == Dictation.Request(host: nil))
    }

    @Test func otherLinksAreNotRequests() {
        #expect(Dictation.Request(URL(string: "iikb://source?url=x")!) == nil)
        #expect(Dictation.Request(URL(string: "tg://dictate")!) == nil)
    }

    @Test func localeSurvivesTheAppHandoffAndOldLinksStillDecode() {
        let request = Dictation.Request(host: "com.apple.mobilenotes", localeIdentifier: "he_IL")
        #expect(Dictation.Request(request.url) == request)
        #expect(request.url.absoluteString.contains("locale=he_IL"))
        #expect(Dictation.Request(URL(string: "iikb://dictate?host=com.apple.mobilenotes")!)?.localeIdentifier == nil)
        #expect(
            Dictation.Request(Dictation.Request(host: nil, localeIdentifier: "en_US").url)?.localeIdentifier == "en_US")
    }

    @Test func madeKeepsTheRecordedLocaleAndReadsLegacyRecords() throws {
        let made = Dictation.Made(
            id: UUID(), date: Date(), seconds: 2, typed: false, written: nil,
            app: nil, mic: nil, localeIdentifier: "he_IL")
        let encoded = try JSONEncoder().encode(made)
        #expect(try JSONDecoder().decode(Dictation.Made.self, from: encoded) == made)
        var object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        object.removeValue(forKey: "localeIdentifier")
        let old = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(Dictation.Made.self, from: old).localeIdentifier == nil)
    }

    @Test func heardNotificationPreservesLocaleAndLegacyCompatibility() throws {
        let note = Dictation.Note.heard("שלום", plain: "שלום", keyboard: 7, id: nil, localeIdentifier: "he_IL")
        #expect(try JSONDecoder().decode(Dictation.Note.self, from: JSONEncoder().encode(note)) == note)
        let old = Data(#"{"heard":{"_0":"Hello","plain":"Hello","keyboard":7}}"#.utf8)
        #expect(
            try JSONDecoder().decode(Dictation.Note.self, from: old)
                == .heard("Hello", plain: "Hello", keyboard: 7, id: nil))
    }
}
