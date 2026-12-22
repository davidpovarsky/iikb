import CryptoKit
import Foundation
import KeyboardCore
import KeyboardStore
import Testing

struct LanguageFilesTests {
    let folder = URL.temporaryDirectory.appending(path: "LanguageFiles \(UUID().uuidString)/Languages")

    /// A list of `words`, as a manifest names it, downloaded from a file here.
    private func list(_ words: String) throws -> Download {
        let file = URL.temporaryDirectory.appending(path: "list \(UUID().uuidString)")
        try Data(words.utf8).write(to: file)
        let digest = SHA256.hash(data: Data(words.utf8)).map { String(format: "%02x", $0) }.joined()
        return Download(url: file, size: words.utf8.count, sha256: digest)
    }

    private func words() throws -> String {
        try String(contentsOf: try #require(LanguageFiles.url(of: "de", in: folder)), encoding: .utf8)
    }

    @Test func bundledHebrewUsesWeightedCorpusAndVendorData() throws {
        let index = try #require(LanguageFiles.hebrewCorpus)
        #expect(index.isWeighted)
        #expect(index.count > 200_000)
        #expect(LanguageFiles.hebrewLegacyCorpus?.count == 27_897)
        #expect(LanguageFiles.lexicon("he")?.wordCount == 881_299)
        #expect(LanguageFiles.hebrewLexicon(for: .modern)?.wordCount == 473_960)
        #expect(LanguageFiles.hebrewLexicon(for: .sacred)?.wordCount == 491_157)
        #expect(LanguageFiles.hebrewAdditionalCorpus?.count == 282_617)
        #expect(LanguageFiles.hebrewValidity?.count == 2_899_079)
        #expect(LanguageFiles.hebrewNetwork?.bytes.count == 1_272_168)
        #expect(LanguageFiles.includesDictaWordlist)
        let native = try #require(LanguageFiles.hebrewNativeSupplement)
        #expect(native.probability(of: "שלום") == 147)
        #expect(native.probability(of: "באפליקציה") == nil)
    }

    @Test func bundledNativeHebrewEnginesLoadAndQuery() throws {
        let modern = try #require(LanguageFiles.hebrewContextSupplement(for: .modern) as? KenLMHebrew)
        let sacred = try #require(LanguageFiles.hebrewContextSupplement(for: .sacred) as? KenLMHebrew)
        #expect(modern.order == 5)
        #expect(sacred.order == 5)
        #expect(modern.proposalIndex?.count == 84_534)
        #expect(sacred.proposalIndex?.count == 123_344)
        #expect(modern.continuations(context: "חברי", limit: 12).contains("הכנסת"))
        #expect(sacred.continuations(context: "אמר", limit: 12).contains("רב"))
        #expect(modern.lift(context: "חברי", word: "הכנסת") > 0)
        #expect(sacred.lift(context: "אמר", word: "רב") > 0)
        #expect(modern.lift(context: "", word: "שלום") == 0)
        #expect(sacred.lift(context: "אמר", word: "zzzzunknown") == 0)
        let spelling = try #require(LanguageFiles.hebrewSpellingSupplement)
        #expect(spelling.index.wordCount == 876_798)
        #expect(spelling.index.entryCount == 6_048_970)
        #expect(spelling.candidates(for: "מקלדט").contains { $0.text == "מקלדת" })
        #expect(spelling.candidates(for: "helllo").isEmpty)
        #expect(spelling.candidates(for: "א").isEmpty)
    }

    @Test func aCachedFileMustStillMatchTheSizeAndDigest() throws {
        let download = try list("ein")
        defer { try? FileManager.default.removeItem(at: download.url) }
        #expect(try download.matches(download.url))
        try Data("ei".utf8).write(to: download.url)
        #expect(try !download.matches(download.url))
        try Data("aus".utf8).write(to: download.url)
        #expect(try !download.matches(download.url))
    }

    @Test func aListFromAnOlderManifestIsOutOfDateUntilTheNewOneIsIn() async throws {
        let old = try list("ein")
        let new = try list("zwei")
        #expect(!LanguageFiles.isCurrent("de", as: old, in: folder))
        try await LanguageFiles.install("de", from: old, in: folder)
        #expect(LanguageFiles.isCurrent("de", as: old, in: folder))
        #expect(!LanguageFiles.isCurrent("de", as: new, in: folder), "the build's manifest names a newer list")
        #expect(LanguageFiles.has("de", in: folder), "the old list stays for the keyboard meanwhile")

        try await LanguageFiles.install("de", from: new, in: folder)
        #expect(LanguageFiles.isCurrent("de", as: new, in: folder))
        #expect(try words() == "zwei")
        #expect(LanguageFiles.installed("de", in: folder) == new.sha256)
    }

    @Test func aDamagedDownloadLeavesTheListItWouldReplace() async throws {
        let old = try list("ein")
        try await LanguageFiles.install("de", from: old, in: folder)
        let damaged = Download(url: try list("zwei").url, size: 4, sha256: old.sha256)
        await #expect(throws: Download.Failure.self) {
            try await LanguageFiles.install("de", from: damaged, in: folder)
        }
        #expect(try words() == "ein")
        #expect(LanguageFiles.isCurrent("de", as: old, in: folder))
    }

    @Test func aFileFromBeforeStampsIsOutOfDate() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("ein".utf8).write(to: try #require(LanguageFiles.url(of: "de", in: folder)))
        #expect(LanguageFiles.has("de", in: folder))
        #expect(LanguageFiles.installed("de", in: folder) == nil)
        #expect(!LanguageFiles.isCurrent("de", as: try list("ein"), in: folder))
    }

    @Test func removingTakesTheStampToo() async throws {
        let new = try list("ein")
        try await LanguageFiles.install("de", from: new, in: folder)
        LanguageFiles.remove("de", in: folder)
        #expect(!LanguageFiles.has("de", in: folder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("ein".utf8).write(to: try #require(LanguageFiles.url(of: "de", in: folder)))
        #expect(
            !LanguageFiles.isCurrent("de", as: new, in: folder), "a stamp left behind would vouch for the wrong file")
    }

    @Test func latinMergedCacheExcludesHebrewAndInvalidatesAfterSourceChanges() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let file = try #require(LanguageFiles.url(of: "de", in: folder))
        func german(_ word: String) throws -> Lexicon {
            let lex = Lexicon(counts: [(word: word, count: 10.0), (word: "nicht", count: 5.0)])
            try lex.bytes.withUnsafeBytes { try Data($0).write(to: file, options: .atomic) }
            return try #require(LanguageFiles.lexicon("de", in: folder))
        }
        let de = try german("zukunft")
        let en = try #require(LanguageFiles.lexicon("en", in: folder))
        let packs = [LanguagePack(.english, lexicon: en), LanguagePack(.german, lexicon: de)]
        #expect(LanguageFiles.mergedLexicon(packs, in: folder) == nil)
        #expect(LanguageFiles.merge(["he", "en", "de"], in: folder))
        let merged = try #require(LanguageFiles.mergedLexicon(packs, in: folder))
        #expect(merged.isWord("zukunft"))
        #expect(merged.isWord("tomorrow"))
        #expect(!merged.isWord("שלום"))
        #expect(!LanguageFiles.merge(["de", "en"], in: folder))
        // Simulate a verified newer German download; its stamp must invalidate the combined file.
        let newer = try german("zukunftsplanung")
        let stamp = folder.appending(path: "de.sha256")
        try Data("new-source-version".utf8).write(to: stamp)
        let changedPacks = [LanguagePack(.english, lexicon: en), LanguagePack(.german, lexicon: newer)]
        #expect(LanguageFiles.mergedLexicon(changedPacks, in: folder) == nil)
        #expect(LanguageFiles.merge(["en", "de"], in: folder))
        #expect(LanguageFiles.mergedLexicon(changedPacks, in: folder)?.isWord("zukunftsplanung") == true)
    }

    @Test func optionalSpanishModelManifestAndCorruptFallback() throws {
        let model = try #require(LanguageFiles.networkDownloads["es"])
        #expect(model.size == 9_497_500)
        #expect(model.sha256 == "9ebcff98aee0f61209192fad1fd0152e35f31011064ce58a62b9d71e2ad5c9ab")
        #expect(LanguageFiles.networkDownloads["he"] == nil)
        #expect(LanguageFiles.network("he", in: folder) == nil)
        #expect(!LanguageFiles.isNetworkCurrent("es", in: folder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let modelURL = try #require(LanguageFiles.networkURL("es", in: folder))
        try Data("HXN1".utf8).write(to: modelURL)
        try Data(model.sha256.utf8).write(to: modelURL.appendingPathExtension("sha256"))
        #expect(!LanguageFiles.isNetworkCurrent("es", in: folder))
        #expect(LanguageFiles.network("es", in: folder) == nil)
        // A file of the expected size with a stale stamp must still fail integrity validation.
        try Data(repeating: 0, count: model.size).write(to: modelURL)
        #expect(!LanguageFiles.isNetworkCurrent("es", in: folder))
        #expect(LanguageFiles.network("es", in: folder) == nil)
        LanguageFiles.remove("es", in: folder)
        #expect(!FileManager.default.fileExists(atPath: modelURL.path))
        #expect(!FileManager.default.fileExists(atPath: modelURL.appendingPathExtension("sha256").path))
    }

}
