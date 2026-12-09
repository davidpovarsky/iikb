import Foundation
import KeyboardCore
import KeyboardEnglish

/// The word data of a language other than English, which the app downloads into the App Group's `Library/Languages/`
/// as `<id>.lexicon` and the keyboard reads in place. It downloads again, so the backup and iCloud leave it out.
/// English is bundled (`Lexicon.english`) and is what the keyboard types when a language's file isn't here.
/// Beside each file, `<id>.sha256` names the manifest entry it came from, so a build whose manifest names a newer list
/// sees the file as out of date, and the app downloads the new one while the keyboard goes on with the old.
nonisolated public enum LanguageFiles {
    /// The files `Resources/Languages/manifest.json` lists, by language, which `scripts/languages` writes as it
    /// publishes them, so the app shows sizes and checks downloads without asking a server.
    public static let downloads: [String: Download] = {
        struct Listed: Decodable {
            let id: String
            let size: Int
            let sha256: String
            let url: URL
        }
        struct Manifest: Decodable { let lexicons: [Listed] }
        guard let url = Bundle.module.url(forResource: "manifest", withExtension: "json", subdirectory: "Languages"),
            let data = try? Data(contentsOf: url),  // file: bundled manifest
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return [:] }
        return Dictionary(
            manifest.lexicons.map { ($0.id, Download(url: $0.url, size: $0.size, sha256: $0.sha256)) },
            uniquingKeysWith: { first, _ in first })
    }()

    public static var folder: URL? {
        AppGroup.library?.appending(path: "Languages", directoryHint: .isDirectory)
    }

    public static func url(of id: String, in folder: URL? = folder) -> URL? {
        folder?.appending(path: "\(id).lexicon")
    }

    private static func stamp(of id: String, in folder: URL?) -> URL? {
        folder?.appending(path: "\(id).sha256")
    }

    public static func has(_ id: String, in folder: URL? = folder) -> Bool {
        url(of: id, in: folder).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// The SHA-256 of the manifest entry the file here came from, or nil when there's no file or it came before stamps.
    public static func installed(_ id: String, in folder: URL? = folder) -> String? {
        guard has(id, in: folder), let stamp = stamp(of: id, in: folder) else { return nil }
        return try? String(contentsOf: stamp, encoding: .utf8)  // file: language stamp
    }

    /// Whether the file here is the one `download` names, rather than a list an older build downloaded.
    public static func isCurrent(_ id: String, as download: Download, in folder: URL? = folder) -> Bool {
        installed(id, in: folder) == download.sha256
    }

    /// The words the keyboard types for `id`: English's for English, a downloaded language's read in place, or nil when
    /// it isn't here or isn't a lexicon.
    /// Mapped read-only data keeps the keyboard's resident memory small.
    /// All three expanded resources are distinct versioned files; retain the previous packs as fallback.
    private static let hebrew: Lexicon? = {
        if let expanded = domainLexicon("he-mixed-expanded") { return expanded }
        if let url = Bundle.module.url(forResource: "he-dicta-noncommercial", withExtension: "lexicon", subdirectory: "Languages"),
           let bytes = Bytes.mapped(url), let lexicon = Lexicon(bytes: bytes) { return lexicon }
        guard let url = Bundle.module.url(forResource: "he", withExtension: "lexicon", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url) else { return nil }
        return Lexicon(bytes: bytes)
    }()

    public static var includesDictaWordlist: Bool {
        Bundle.module.url(forResource: "he-dicta-noncommercial", withExtension: "lexicon", subdirectory: "Languages") != nil
    }

    private static func domainLexicon(_ name: String) -> Lexicon? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "lexicon", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url) else { return nil }
        return Lexicon(bytes: bytes)
    }

    private static let modernHebrew = domainLexicon("he-modern-expanded") ?? domainLexicon("he-modern")
    private static let sacredHebrew = domainLexicon("he-sacred-expanded") ?? domainLexicon("he-sacred")

    public static let hebrewAdditionalCorpus: CorpusContextIndex? = {
        guard let url = Bundle.module.url(forResource: "he-context-expanded", withExtension: "contexts", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url), let index = CorpusContextIndex(bytes: bytes), index.isWeighted else { return nil }
        return index
    }()

    public static func hebrewLexicon(for mode: HebrewPredictionMode) -> Lexicon? {
        switch mode {
        case .mixed: nil
        case .modern: modernHebrew
        case .sacred: sacredHebrew
        }
    }

    public static let hebrewValidity: HebrewValidityIndex? = {
        guard includesDictaWordlist,
              let url = Bundle.module.url(forResource: "he-dicta-valid", withExtension: "words", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url) else { return nil }
        return HebrewValidityIndex(bytes: bytes)
    }()

    private static let modernKenLM = loadKenLM("he-modern")
    private static let sacredKenLM = loadKenLM("he-sacred")
    private static func loadKenLM(_ name: String) -> KenLMHebrew? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "klm", subdirectory: "Languages")
        else { return nil }
        let proposals = Bundle.module.url(forResource: name + "-kenlm", withExtension: "contexts", subdirectory: "Languages")
            .flatMap { Bytes.mapped($0) }.flatMap { CorpusContextIndex(bytes: $0) }
        return KenLMHebrew(url:url, proposals: proposals)
    }

    public static func hebrewContextSupplement(for mode: HebrewPredictionMode) -> (any HebrewContextSupplement)? {
        switch mode {
        case .modern: modernKenLM
        case .sacred: sacredKenLM
        case .mixed: MixedKenLMHebrew(modern:modernKenLM,sacred:sacredKenLM)
        }
    }

    public static let hebrewSpellingSupplement: SymSpellHebrew? = {
        guard let url = Bundle.module.url(forResource:"he-symspell",withExtension:"nss",subdirectory:"Languages"),
              let bytes = Bytes.mapped(url), let index = HebrewDeleteIndex(bytes:bytes) else { return nil }
        return SymSpellHebrew(index:index)
    }()

    public static let hebrewNativeSupplement: LatinIMESuggestions? = {
        guard let url = Bundle.module.url(forResource: "iw-native", withExtension: "dict", subdirectory: "Languages")
        else { return nil }
        return LatinIMESuggestions(dictionary: url)
    }()

    public static let hebrewNetwork: Network? = {
        if let url = Bundle.module.url(forResource: "he-network-v3", withExtension: "network", subdirectory: "Languages"),
           let bytes = Bytes.mapped(url), let network = Network(bytes: bytes) {
            return network
        }
        guard let url = Bundle.module.url(forResource: "he", withExtension: "network", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url) else { return nil }
        return Network(bytes: bytes)
    }()

    public static let hebrewCorpus: CorpusContextIndex? = {
        if let url = Bundle.module.url(forResource: "he-context-v3", withExtension: "contexts", subdirectory: "Languages"),
           let bytes = Bytes.mapped(url), let index = CorpusContextIndex(bytes: bytes), index.isWeighted {
            return index
        }
        return hebrewLegacyCorpus
    }()

    public static let hebrewLegacyCorpus: CorpusContextIndex? = {
        guard let url = Bundle.module.url(forResource: "he", withExtension: "contexts", subdirectory: "Languages"),
              let bytes = Bytes.mapped(url) else { return nil }
        return CorpusContextIndex(bytes: bytes)
    }()

    public static let hebrewContexts: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "he-context", withExtension: "txt", subdirectory: "Languages"),
              let content = try? String(contentsOf: url, encoding: .utf8) else { return [:] } // file: bundled Hebrew context fixtures
        var counts: [String: [String: Int]] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ").map(String.init)
            for index in words.indices where index > 0 {
                counts[words[index-1], default: [:]][words[index], default: 0] += 1
                if index > 1 {
                    counts[words[index-2] + " " + words[index-1], default: [:]][words[index], default: 0] += 1
                }
            }
        }
        return counts.mapValues { values in
            values.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        }
    }()

    public static func lexicon(_ id: String) -> Lexicon? {
        if id == "en" { return .english }
        if id == "he" { return hebrew }
        guard let url = url(of: id), let bytes = Bytes.mapped(url) else { return nil }
        return Lexicon(bytes: bytes)
    }

    /// Downloads `id`'s file as `download` names it, which the keyboard reads only once it's whole and checked, then
    /// stamps it with the manifest entry it came from.
    public static func install(
        _ id: String, from download: Download, in folder: URL? = folder, resumingFrom resumeData: Data? = nil,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws(Download.Failure) {
        guard let url = url(of: id, in: folder), let stamp = stamp(of: id, in: folder) else {
            throw Download.Failure(reason: CocoaError(.fileNoSuchFile).localizedDescription)
        }
        try await download.fetch(to: url, resumingFrom: resumeData, progress: progress)
        do {
            try Data(download.sha256.utf8).write(to: stamp, options: .atomic)  // file: language stamp
        } catch {
            throw Download.Failure(reason: error.localizedDescription)
        }
    }

    public static func remove(_ id: String, in folder: URL? = folder) {
        for url in [url(of: id, in: folder), stamp(of: id, in: folder)].compactMap(\.self) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
