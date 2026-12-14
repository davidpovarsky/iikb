import Foundation
import Testing

@testable import KeyboardStore

struct NivCloudCredentialTests {
    private func store() -> NivCloudCredentialStore {
        NivCloudCredentialStore(service: "com.itorah.niv.tests.cloud.\(UUID().uuidString)")
    }

    private func session(_ letter: Character) -> NivCloudSession {
        NivCloudSession(
            token: String(repeating: String(letter), count: 43), expiresAt: .now.addingTimeInterval(14 * 86400))
    }

    @Test func rejectedDateValidSessionIsUnavailableAcrossStoreInstances() throws {
        let service = "com.itorah.niv.tests.cloud.\(UUID().uuidString)"
        let app = NivCloudCredentialStore(service: service)
        let keyboard = NivCloudCredentialStore(service: service)
        defer { app.remove() }
        let value = session("a")
        try #require(app.save(value))
        #expect(keyboard.session()?.token == value.token)
        try #require(keyboard.reject(value.token))
        #expect(value.isValid)
        #expect(value.expiresAt.timeIntervalSinceNow > 7 * 86400)
        #expect(app.session() == nil)
        #expect(!app.save(value))
        #expect(app.session() == nil)
    }

    @Test func lateOldRejectionDoesNotInvalidateRotatedSession() throws {
        let access = store()
        defer { access.remove() }
        let old = session("a")
        let next = session("b")
        try #require(access.save(old))
        try #require(access.save(next))
        try #require(access.reject(old.token))
        #expect(access.session()?.token == next.token)
    }

    @Test func lateOldRejectionCannotUndoNewRejection() throws {
        let access = store()
        defer { access.remove() }
        let old = session("a")
        let next = session("b")
        try #require(access.save(old))
        try #require(access.save(next))
        try #require(access.reject(next.token))
        try #require(access.reject(old.token))
        #expect(access.session() == nil)
        #expect(!access.save(next))
    }

    @Test func renewalPreservesARejectionRecordedBeforeSave() throws {
        let access = store()
        defer { access.remove() }
        let next = session("b")
        try #require(access.reject(next.token))
        #expect(!access.save(next))
        #expect(access.session() == nil)
        let rotated = session("c")
        try #require(access.save(rotated))
        #expect(access.session()?.token == rotated.token)
    }

    @Test func repeatedRejectionIsIdempotentAndOptOutCannotRestoreASession() throws {
        let access = store()
        defer { access.remove() }
        let value = session("a")
        try #require(access.save(value))
        try #require(access.reject(value.token))
        try #require(access.reject(value.token))
        #expect(access.session() == nil)
        try #require(access.remove())
        try #require(access.reject(value.token))
        #expect(access.session() == nil)
        try #require(access.save(session("b")))
    }

    @Test func invalidAndExpiredSessionsAreNotPersisted() {
        let access = store()
        defer { access.remove() }
        #expect(!access.save(NivCloudSession(token: "invalid", expiresAt: .distantFuture)))
        #expect(!access.reject("invalid"))
        #expect(!access.save(NivCloudSession(token: session("a").token, expiresAt: .distantPast)))
        #expect(access.session() == nil)
    }
}
