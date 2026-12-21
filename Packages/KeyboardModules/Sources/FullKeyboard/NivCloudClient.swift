import Foundation
import KeyboardCore
import KeyboardStore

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
    @concurrent static func predict(_ plan: NivCloudPlan, code: String) async -> [String] {
        guard !Task.isCancelled else { return [] }
        // timer: source answer
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 0.8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(Request(context: plan.context, prefix: plan.prefix))
        guard let (data, response) = try? await session.data(for: request), !Task.isCancelled else { return [] }
        switch NivCloudResponse.decode(data, response: response, endpoint: endpoint, prefix: plan.prefix) {
        case .suggestions(let words): return words
        case .sessionRejected:
            NivCloudAccess.reject(code)
            return []
        case .unavailable: return []
        }
    }
}
