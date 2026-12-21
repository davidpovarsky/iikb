import Foundation

nonisolated enum NivCloudResponse: Equatable {
    case suggestions([String])
    case sessionRejected
    case unavailable

    private struct Payload: Decodable {
        struct Entry: Decodable {
            let word: String
            let rank: Int
        }
        let model: String
        let eligible: Bool
        let suggestions: [Entry]
    }

    static func decode(_ data: Data, response: URLResponse, endpoint: URL, prefix: String) -> Self {
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { return .unavailable }
        if http.statusCode == 401 || http.statusCode == 403 { return .sessionRejected }
        guard http.statusCode == 200, data.count <= 4096,
            let answer = try? JSONDecoder().decode(Payload.self, from: data),
            answer.eligible, answer.model == "dictabert", answer.suggestions.count <= (prefix.isEmpty ? 3 : 2),
            answer.suggestions.enumerated().allSatisfy({ $0.offset + 1 == $0.element.rank })
        else { return .unavailable }
        return .suggestions(answer.suggestions.map(\.word))
    }
}
