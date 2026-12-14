import CryptoKit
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
    private static let manifestDownloads: (lexicons: [String: Download], networks: [String: Download]) = {
        struct Listed: Decodable {
            let id: String
            let size: Int
            let sha256: String
            let url: URL
        }
        struct Manifest: Decodable {
            let lexicons: [Listed]
            let networks: [Listed]?
        }
        guard let url = Bundle.module.url(forResource: "manifest", withExtension: "json", subdirectory: "Languages"),
            let data = try? Data(contentsOf: url),  // file: bundled manifest
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return ([:], [:]) }
        func downloads(_ files: [Listed]) -> [String: Download] {
            Dictionary(
                files.map { ($0.id, Download(url: $0.url, size: $0.size, sha256: $0.sha256)) },
                uniquingKeysWith: { first, _ in first })
        }
        return (downloads(manifest.lexicons), downloads(manifest.networks ?? []))
    }()
    public static let downloads = manifestDownloads.lexicons
    public static let networkDownloads = manifestDownloads.networks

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
        if let url = Bundle.module.url(
            forResource: "he-dicta-noncommercial", withExtension: "lexicon", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url), let lexicon = Lexicon(bytes: bytes)
        {
            return lexicon
        }
        guard let url = Bundle.module.url(forResource: "he", withExtension: "lexicon", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url)
        else { return nil }
        return Lexicon(bytes: bytes)
    }()

    public static var includesDictaWordlist: Bool {
        Bundle.module.url(forResource: "he-dicta-noncommercial", withExtension: "lexicon", subdirectory: "Languages")
            != nil
    }

    private static func domainLexicon(_ name: String) -> Lexicon? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "lexicon", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url)
        else { return nil }
        return Lexicon(bytes: bytes)
    }

    private static let modernHebrew = domainLexicon("he-modern-expanded") ?? domainLexicon("he-modern")
    private static let sacredHebrew = domainLexicon("he-sacred-expanded") ?? domainLexicon("he-sacred")

    public static let hebrewAdditionalCorpus: CorpusContextIndex? = {
        guard
            let url = Bundle.module.url(
                forResource: "he-context-expanded", withExtension: "contexts", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url), let index = CorpusContextIndex(bytes: bytes), index.isWeighted
        else { return nil }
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
            let url = Bundle.module.url(
                forResource: "he-dicta-valid", withExtension: "words", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url)
        else { return nil }
        return HebrewValidityIndex(bytes: bytes)
    }()

    private static let modernKenLM = loadKenLM("he-modern")
    private static let sacredKenLM = loadKenLM("he-sacred")
    private static let conversationalModernKenLM: KenLMHebrew? = {
        guard let conversation = loadKenLM("he-conversation") else { return modernKenLM }
        return loadKenLM("he-modern", coldPredictionModel: conversation) ?? modernKenLM
    }()
    private static func loadKenLM(
        _ name: String, coldPredictionModel: KenLMHebrew? = nil
    ) -> KenLMHebrew? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "klm", subdirectory: "Languages")
        else { return nil }
        let proposals = Bundle.module.url(
            forResource: name + "-kenlm", withExtension: "contexts", subdirectory: "Languages"
        )
        .flatMap { Bytes.mapped($0) }.flatMap { CorpusContextIndex(bytes: $0) }
        return KenLMHebrew(url: url, proposals: proposals, coldPredictionModel: coldPredictionModel)
    }

    public static func hebrewContextSupplement(for mode: HebrewPredictionMode) -> (any HebrewContextSupplement)? {
        switch mode {
        case .modern: conversationalModernKenLM
        case .sacred: sacredKenLM
        case .mixed: MixedKenLMHebrew(modern: modernKenLM, sacred: sacredKenLM)
        }
    }

    public static let hebrewSpellingSupplement: SymSpellHebrew? = {
        guard let url = Bundle.module.url(forResource: "he-symspell", withExtension: "nss", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url), let index = HebrewDeleteIndex(bytes: bytes)
        else { return nil }
        return SymSpellHebrew(index: index)
    }()

    public static let hebrewNativeSupplement: LatinIMESuggestions? = {
        guard let url = Bundle.module.url(forResource: "iw-native", withExtension: "dict", subdirectory: "Languages")
        else { return nil }
        return LatinIMESuggestions(dictionary: url)
    }()

    public static let hebrewNetwork: Network? = {
        if let url = Bundle.module.url(
            forResource: "he-network-v3", withExtension: "network", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url), let network = Network(bytes: bytes)
        {
            return network
        }
        guard let url = Bundle.module.url(forResource: "he", withExtension: "network", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url)
        else { return nil }
        return Network(bytes: bytes)
    }()

    public static let hebrewCorpus: CorpusContextIndex? = {
        if let url = Bundle.module.url(
            forResource: "he-context-v3", withExtension: "contexts", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url), let index = CorpusContextIndex(bytes: bytes), index.isWeighted
        {
            return index
        }
        return hebrewLegacyCorpus
    }()

    public static let hebrewLegacyCorpus: CorpusContextIndex? = {
        guard let url = Bundle.module.url(forResource: "he", withExtension: "contexts", subdirectory: "Languages"),
            let bytes = Bytes.mapped(url)
        else { return nil }
        return CorpusContextIndex(bytes: bytes)
    }()

    public static let hebrewContexts: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "he-context", withExtension: "txt", subdirectory: "Languages"),
            let content = try? String(contentsOf: url, encoding: .utf8)  // file: bundled Hebrew context fixtures
        else { return [:] }
        var counts: [String: [String: Int]] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ").map(String.init)
            for index in words.indices where index > 0 {
                counts[words[index - 1], default: [:]][words[index], default: 0] += 1
                if index > 1 {
                    counts[words[index - 2] + " " + words[index - 1], default: [:]][words[index], default: 0] += 1
                }
            }
        }
        return counts.mapValues { values in
            values.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        }
    }()

    public static func lexicon(_ id: String, in folder: URL? = folder) -> Lexicon? {
        if id == "en" { return .english }
        if id == "he" { return hebrew }
        guard let url = url(of: id, in: folder), let bytes = Bytes.mapped(url) else { return nil }
        return Lexicon(bytes: bytes)
    }

    /// Optional upstream next-word models are separate from Niv's bundled Hebrew models.
    public static func networkURL(_ id: String, in folder: URL? = folder) -> URL? {
        guard networkDownloads[id] != nil else { return nil }
        return folder?.appending(path: "\(id).network")
    }

    private static func networkStamp(_ id: String, in folder: URL?) -> URL? {
        networkURL(id, in: folder)?.appendingPathExtension("sha256")
    }

    public static func installedNetwork(_ id: String, in folder: URL? = folder) -> String? {
        guard let url = networkURL(id, in: folder),
            let stamp = networkStamp(id, in: folder),
            FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return try? String(contentsOf: stamp, encoding: .utf8)  // file: language model stamp
    }

    /// Cheap cache signature. Replacing even a previously damaged model invalidates the keyboard's cached corrector.
    public static func networkRevision(_ id: String, in folder: URL? = folder) -> String {
        guard let url = networkURL(id, in: folder),
            let stamp = installedNetwork(id, in: folder),
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        else { return "" }
        return "\(stamp):\(values.fileSize ?? 0):\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
    }

    private static func verifiedNetworkBytes(_ id: String, in folder: URL?) -> Bytes? {
        guard let item = networkDownloads[id], let url = networkURL(id, in: folder),
            installedNetwork(id, in: folder) == item.sha256,
            let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
            values.fileSize == item.size, let bytes = Bytes.mapped(url)
        else { return nil }
        let digest = bytes.withUnsafeBytes {
            SHA256.hash(data: Data($0)).map { String(format: "%02x", $0) }.joined()
        }
        return digest == item.sha256 ? bytes : nil
    }

    public static func isNetworkCurrent(_ id: String, in folder: URL? = folder) -> Bool {
        verifiedNetworkBytes(id, in: folder) != nil
    }

    public static func network(_ id: String, in folder: URL? = folder) -> Network? {
        guard let bytes = verifiedNetworkBytes(id, in: folder) else { return nil }
        return Network(bytes: bytes)
    }

    public static func installNetwork(
        _ id: String, in folder: URL? = folder, resumingFrom resumeData: Data? = nil,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws(Download.Failure) {
        guard let item = networkDownloads[id], let url = networkURL(id, in: folder),
            let stamp = networkStamp(id, in: folder)
        else {
            throw Download.Failure(reason: "Language model unavailable.")
        }
        try await item.fetch(to: url, resumingFrom: resumeData, progress: progress)
        do {
            try Data(item.sha256.utf8).write(to: stamp, options: .atomic)  // file: language model stamp
        } catch {
            throw Download.Failure(reason: error.localizedDescription)
        }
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
        for url in [
            url(of: id, in: folder), stamp(of: id, in: folder),
            networkURL(id, in: folder), networkStamp(id, in: folder),
        ].compactMap(\.self) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Only languages that share the Latin script enter a merged dictionary.
    private static func latinIDs(_ ids: [String]) -> [String] {
        let supported = Set(Language.all.filter { $0 != .hebrew }.map(\.id))
        return Set(ids.filter { supported.contains($0) }).sorted()
    }

    private static let bundledEnglishHash = Lexicon.english.bytes.withUnsafeBytes {
        SHA256.hash(data: Data($0)).map { String(format: "%02x", $0) }.joined()
    }

    private static func mergeStamp(_ packs: [LanguagePack], in folder: URL?) -> String? {
        let ids = latinIDs(packs.map(\.language.id))
        guard ids.count > 1, ids.count == packs.count else { return nil }
        let parts = packs.sorted { $0.language.id < $1.language.id }.map { pack in
            let id = pack.language.id
            let hash = id == "en" ? bundledEnglishHash : installed(id, in: folder) ?? ""
            return "\(id) \(hash) \(pack.lexicon.bytes.count)"
        }
        return (["latin-merge-v1"] + parts).joined(separator: "\n")
    }

    /// The app creates this mapped file. The extension never builds a combined lexicon itself.
    public static func mergedLexicon(_ packs: [LanguagePack], in folder: URL? = folder) -> Lexicon? {
        guard let parts = mergeStamp(packs, in: folder) else { return nil }
        let name = latinIDs(packs.map(\.language.id)).joined(separator: "+")
        guard installed(name, in: folder) == parts else { return nil }
        return lexicon(name, in: folder)
    }

    /// Build a combined Latin dictionary in the containing app, never merge Hebrew domain dictionaries.
    /// A stale/missing file simply leaves the keyboard on its selected primary language.
    @discardableResult
    public static func merge(_ requested: [String], in folder: URL? = folder) -> Bool {
        guard let folder else { return false }
        let ids = latinIDs(requested)
        guard ids.count > 1 else { return false }
        let packs = ids.compactMap { id in
            lexicon(id, in: folder).map { LanguagePack(.named(id), lexicon: $0) }
        }
        guard packs.count == ids.count,
            Set(packs.flatMap { $0.lexicon.letters }).count <= 255,
            let parts = mergeStamp(packs, in: folder)
        else { return false }
        let name = ids.joined(separator: "+")
        guard mergedLexicon(packs, in: folder) == nil,
            var target = url(of: name, in: folder), let stamp = stamp(of: name, in: folder)
        else { return false }
        let merged = Lexicon(merging: packs.map(\.lexicon))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // file: reproducible merged language cache, not kept user data
            try merged.bytes.withUnsafeBytes { try Data($0).write(to: target, options: .atomic) }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
            // file: reproducible merged cache source-version stamp
            try Data(parts.utf8).write(to: stamp, options: .atomic)
            return true
        } catch {
            return false
        }
    }

}
