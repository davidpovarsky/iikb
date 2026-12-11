import CryptoKit
import DeviceCheck
import Foundation
import KeyboardStore
import Observation

/// App Attest is not supported in custom keyboard extensions. The containing app obtains the session,
/// and the existing shared Keychain makes it available to the keyboard without an account or access code.
@Observable final class NivCloudRegistration {
    static let shared = NivCloudRegistration()
    enum Status {
        case off, registering, ready, unavailable
        var title: String {
            switch self {
            case .off: "Cloud prediction is off"
            case .registering: "Connecting automatically…"
            case .ready: "Connected automatically"
            case .unavailable: "Cloud unavailable — local prediction active"
            }
        }
    }
    private(set) var status: Status = .off
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let attest = DCAppAttestService.shared
    private let keyName = "niv.cloud.attested-key.v2"
    private let pendingName = "niv.cloud.pending-registration.v2"
    private let root = URL(string: "https://niv-130-110-238-163.nip.io")!

    private struct Pending: Codable {
        let keyID: String
        let challenge: String
        let expires: Date
    }
    private struct ChallengeRequest: Encodable {
        let keyID: String
        let action: String
    }
    private struct Challenge: Decodable {
        let challenge: String
        let expiresIn: Int
    }
    private struct Proof: Encodable {
        let keyID: String
        let challenge: String
        let proof: String
    }
    private struct SessionResponse: Decodable {
        let token: String
        let expiresIn: Int
    }
    private enum Failure: Error { case request, unknownKey, rejected }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        nonisolated func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
    @ObservationIgnored private lazy var network: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 12  // timer: source answer
        config.timeoutIntervalForResource = 20  // timer: source answer
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    func sync() {
        NivCloudAccess.removeLegacyCode()
        guard SettingsStore.load().cloudHebrewPrediction else {
            generation += 1
            work?.cancel()
            work = nil
            let previous = NivCloudAccess.load()
            NivCloudAccess.remove()
            status = .off
            if let previous { Task { await revoke(previous) } }
            return
        }
        if let session = NivCloudAccess.session(), session.expiresAt.timeIntervalSinceNow > 7 * 86400 {
            status = .ready
            return
        }
        guard attest.isSupported else {
            status = .unavailable
            return
        }
        guard work == nil else { return }
        generation += 1
        let attempt = generation
        status = .registering
        work = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == attempt { self.work = nil } }
            do {
                let session = try await self.obtain()
                guard !Task.isCancelled, self.generation == attempt, SettingsStore.load().cloudHebrewPrediction else {
                    await self.revoke(session.token)
                    return
                }
                guard NivCloudAccess.save(session) else {
                    await self.revoke(session.token)
                    throw Failure.request
                }
                self.status = .ready
            } catch {
                guard self.generation == attempt, !Task.isCancelled else { return }
                self.status = NivCloudAccess.session() != nil ? .ready : .unavailable
            }
        }
    }

    private func post<T: Encodable, R: Decodable>(_ path: String, _ payload: T, as: R.Type) async throws -> R {
        var request = URLRequest(url: root.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await network.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw Failure.request }
        if http.statusCode == 409 { throw Failure.unknownKey }
        if http.statusCode == 403 { throw Failure.rejected }
        guard http.statusCode == 200, data.count <= 4096 else { throw Failure.request }
        return try JSONDecoder().decode(R.self, from: data)
    }

    private func challenge(key: String, action: String) async throws -> Challenge {
        let result = try await post("v2/challenge", ChallengeRequest(keyID: key, action: action), as: Challenge.self)
        guard let raw = Data(base64Encoded: result.challenge), raw.count == 32,
            (1...600).contains(result.expiresIn)
        else { throw Failure.request }
        return result
    }

    private func session(_ response: SessionResponse) throws -> NivCloudSession {
        guard (1...30 * 86400).contains(response.expiresIn) else { throw Failure.request }
        let value = NivCloudSession(
            token: response.token, expiresAt: Date().addingTimeInterval(Double(response.expiresIn)))
        guard value.isValid else { throw Failure.request }
        return value
    }

    private func obtain() async throws -> NivCloudSession {
        let defaults = UserDefaults.standard
        if let key = defaults.string(forKey: keyName) {
            do {
                let c = try await challenge(key: key, action: "renew")
                guard let raw = Data(base64Encoded: c.challenge) else { throw Failure.request }
                let proof = try await attest.generateAssertion(key, clientDataHash: Data(SHA256.hash(data: raw)))
                let reply = try await post(
                    "v2/renew",
                    Proof(
                        keyID: key, challenge: c.challenge,
                        proof: proof.base64EncodedString()), as: SessionResponse.self)
                defaults.removeObject(forKey: pendingName)
                return try session(reply)
            } catch Failure.unknownKey {
                // A previously created key may not yet have been registered. Resume its pending attestation.
                if defaults.data(forKey: pendingName) == nil { defaults.removeObject(forKey: keyName) }
            } catch let error as DCError where error.code == .invalidKey {
                defaults.removeObject(forKey: keyName)
                defaults.removeObject(forKey: pendingName)
            }
        }
        var pending = defaults.data(forKey: pendingName).flatMap { try? JSONDecoder().decode(Pending.self, from: $0) }
        if let old = pending, old.expires <= Date() {
            defaults.removeObject(forKey: pendingName)
            defaults.removeObject(forKey: keyName)
            pending = nil
        }
        if pending == nil {
            let key = try await attest.generateKey()
            let c = try await challenge(key: key, action: "register")
            let next = Pending(
                keyID: key, challenge: c.challenge, expires: Date().addingTimeInterval(Double(c.expiresIn)))
            defaults.set(key, forKey: keyName)
            defaults.set(try JSONEncoder().encode(next), forKey: pendingName)
            pending = next
        }
        guard let p = pending, let raw = Data(base64Encoded: p.challenge), raw.count == 32 else {
            throw Failure.request
        }
        do {
            let proof = try await attest.attestKey(p.keyID, clientDataHash: Data(SHA256.hash(data: raw)))
            let result = try await post(
                "v2/register",
                Proof(
                    keyID: p.keyID, challenge: p.challenge,
                    proof: proof.base64EncodedString()), as: SessionResponse.self)
            defaults.removeObject(forKey: pendingName)
            return try session(result)
        } catch Failure.rejected {
            defaults.removeObject(forKey: pendingName)
            defaults.removeObject(forKey: keyName)
            throw Failure.rejected
        } catch let error as DCError where error.code != .serverUnavailable {
            defaults.removeObject(forKey: pendingName)
            defaults.removeObject(forKey: keyName)
            throw error
        }
    }

    private func revoke(_ token: String) async {
        var request = URLRequest(url: root.appending(path: "v2/revoke"), cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        _ = try? await network.data(for: request)
    }
}
