import Foundation
import Testing

@testable import FullKeyboard

struct NivCloudResponseTests {
    private let endpoint = URL(string: "https://niv.example.test/v1/predict")!
    private let valid = Data(
        #"{"model":"dictabert","eligible":true,"suggestions":[{"word":"שלום","rank":1},{"word":"שלח","rank":2}]}"#.utf8)

    private func decode(_ status: Int, data: Data? = nil, url: URL? = nil, prefix: String = "ש") throws
        -> NivCloudResponse
    {
        let response = try #require(
            HTTPURLResponse(url: url ?? endpoint, statusCode: status, httpVersion: nil, headerFields: nil))
        return NivCloudResponse.decode(data ?? valid, response: response, endpoint: endpoint, prefix: prefix)
    }

    @Test func onlyAuthenticationFailuresRejectTheSession() throws {
        for status in [401, 403] { #expect(try decode(status) == .sessionRejected) }
        for status in [301, 302, 400, 404, 409, 429, 500, 503] {
            #expect(try decode(status) == .unavailable)
        }
    }

    @Test func otherEndpointsNeverInvalidateCredentialsOrSupplySuggestions() throws {
        for status in [200, 401, 403] {
            #expect(try decode(status, url: URL(string: "https://other.example.test/v1/predict")) == .unavailable)
        }
    }

    @Test func validPayloadPreservesRankedSuggestions() throws {
        #expect(try decode(200) == .suggestions(["שלום", "שלח"]))
    }

    @Test func malformedAndOversizedPayloadsAreUnavailable() throws {
        #expect(try decode(200, data: Data("invalid".utf8)) == .unavailable)
        #expect(try decode(200, data: valid + Data(repeating: 32, count: 4096)) == .unavailable)
        for payload in [
            #"{"model":"other","eligible":true,"suggestions":[]}"#,
            #"{"model":"dictabert","eligible":false,"suggestions":[]}"#,
            #"{"model":"dictabert","eligible":true,"suggestions":[{"word":"שלום","rank":2}]}"#,
        ] {
            #expect(try decode(200, data: Data(payload.utf8)) == .unavailable)
        }
    }

    @Test func nextWordAndPrefixKeepTheirOriginalLimits() throws {
        let data = Data(
            #"{"model":"dictabert","eligible":true,"suggestions":[{"word":"שלום","rank":1},{"word":"שלח","rank":2},{"word":"שאלה","rank":3}]}"#
                .utf8)
        #expect(try decode(200, data: data) == .unavailable)
        #expect(try decode(200, data: data, prefix: "") == .suggestions(["שלום", "שלח", "שאלה"]))
    }
}
