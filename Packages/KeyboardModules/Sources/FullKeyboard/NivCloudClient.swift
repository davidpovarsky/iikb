import Foundation
import KeyboardCore

nonisolated private final class NivNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

nonisolated enum NivCloudClient {
    private static let endpoint = URL(string: "https://niv-130-110-238-163.nip.io/v1/predict")!
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 0.8  // timer: source answer
        config.timeoutIntervalForResource = 0.9  // timer: source answer
        return URLSession(configuration: config, delegate: NivNoRedirect(), delegateQueue: nil)
    }()
    private struct Request: Encodable {
        let context: String
        let prefix: String
        let mode = "modern"
    }
    private struct Response: Decodable {
        struct Entry: Decodable {
            let word: String
            let rank: Int
        }
        let model: String
        let eligible: Bool
        let suggestions: [Entry]
    }

    @concurrent static func predict(_ plan: NivCloudPlan, code: String) async -> [String] {
        guard !Task.isCancelled else { return [] }
        // timer: source answer
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 0.8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(Request(context: plan.context, prefix: plan.prefix))
        guard let (data, response) = try? await session.data(for: request),
            !Task.isCancelled, let http = response as? HTTPURLResponse,
            http.statusCode == 200, http.url == endpoint, data.count <= 4096,
            let answer = try? JSONDecoder().decode(Response.self, from: data),
            answer.eligible, answer.model == "dictabert", answer.suggestions.count <= (plan.prefix.isEmpty ? 3 : 2),
            answer.suggestions.enumerated().allSatisfy({ $0.offset + 1 == $0.element.rank })
        else { return [] }
        return answer.suggestions.map(\.word)
    }
}
