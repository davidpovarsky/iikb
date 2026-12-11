import Foundation
import SQLite3

/// Read-only, bounded-cache port of the pinned Dicta Wordlist lookup/ranking semantics.
/// The complete source rows remain in the SQLite store, including all original columns.
public final class DictaMorphologyIndex {
    public enum Failure: Error {
        case open, schema
        case query(String)
    }
    public struct Analysis: Codable {
        public let id: Int64
        public let lemmaID: Int64
        public let prefix: String
        public let wordform: String
        public let word: String
        public let haser: String?
        public let malehForms: [String]
        public let lex: String?
        public let lexMaleh: String?
        public let root: String?
        public let morphology: [String: String]
        public let flags: [String: Bool]
        public let function: [String: Bool]?
        public let genres: [String]
        public let spelling: String
        public let rank: [Int]
    }
    private struct Prefix: Decodable {
        let fns: [[String: Bool]]
        let rare: [String: Bool]
    }
    private struct Key: Hashable {
        let prefix: String
        let wordform: String
        let lemma: Int64
        let morph: [String]
    }
    private let db: OpaquePointer
    private let lock = NSLock()
    private let prefixes: [String: Prefix]
    private let features: [String: [String]]
    private let anchorFeatures: [String: [String]]
    private let genreNames: [String]
    private static let morph = [
        "pos", "binyan", "gender", "number", "person", "tense", "status", "suffix_function", "suffix_gender",
        "suffix_number", "suffix_person",
    ]
    private static let flags = [
        "shortened_form", "inversive_vav", "extended_form", "poetry", "aramaic", "pre_modern_form", "loazi_word",
        "passive", "tanakh", "artificial", "rabbinic",
    ]
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL) throws {
        var conn: OpaquePointer?
        guard sqlite3_open_v2(url.path, &conn, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let conn
        else {
            if let conn { sqlite3_close(conn) }
            throw Failure.open
        }
        do {
            guard
                sqlite3_exec(
                    conn,
                    "PRAGMA query_only=ON; PRAGMA cache_size=-2048; PRAGMA mmap_size=0; PRAGMA temp_store=MEMORY;", nil,
                    nil, nil) == SQLITE_OK
            else { throw Failure.schema }
            let app = try Self.rows(conn, "PRAGMA application_id", []).first?["application_id"] as? Int64
            let version = try Self.rows(conn, "PRAGMA user_version", []).first?["user_version"] as? Int64
            guard app == 0x4E49_564D, version == 1 else { throw Failure.schema }
            func metadata(_ key: String) throws -> [String: Any] {
                guard
                    let s = try Self.rows(conn, "SELECT value FROM metadata WHERE key=?", [key]).first?["value"]
                        as? String,
                    let object = try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any]
                else { throw Failure.schema }
                return object
            }
            let source = try metadata("source_lock")
            guard source["revision"] as? String == "070dbcf1cfaeeb65fdaef14a6694351dc7570536" else {
                throw Failure.schema
            }
            let word = try metadata("words_features")
            let att = try metadata("attested_features")
            func names(_ f: [String: Any]) throws -> [String: [String]] {
                var result: [String: [String]] = [:]
                for col in Self.morph {
                    guard let a = f[col] as? [String: Any], let list = a["names"] as? [String] else {
                        throw Failure.schema
                    }
                    result[col] = list
                }
                return result
            }
            self.features = try names(word)
            self.anchorFeatures = try names(att)
            guard let g = att["genres"] as? [String: Any], let f = g["feature"] as? [String: Any],
                let names = f["names"] as? [String]
            else { throw Failure.schema }
            self.genreNames = names
            var table: [String: Prefix] = [:]
            for row in try Self.rows(conn, "SELECT prefix,spec FROM prefixes ORDER BY prefix", []) {
                guard let key = row["prefix"] as? String, let spec = row["spec"] as? String else {
                    throw Failure.schema
                }
                table[key] = try JSONDecoder().decode(Prefix.self, from: Data(spec.utf8))
            }
            guard table.count == 328 else { throw Failure.schema }
            self.prefixes = table
            self.db = conn
        } catch {
            sqlite3_close(conn)
            throw error
        }
    }
    deinit { sqlite3_close(db) }
    private static func rows(_ db: OpaquePointer, _ sql: String, _ values: [String]) throws -> [[String: Any]] {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
            throw Failure.query(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        for (i, v) in values.enumerated() {
            guard v.withCString({ sqlite3_bind_text(s, Int32(i + 1), $0, -1, transient) }) == SQLITE_OK else {
                throw Failure.query("bind")
            }
        }
        let cols = (0..<sqlite3_column_count(s)).map { String(cString: sqlite3_column_name(s, $0)) }
        var result: [[String: Any]] = []
        while true {
            let rc = sqlite3_step(s)
            if rc == SQLITE_DONE { return result }
            guard rc == SQLITE_ROW else { throw Failure.query(String(cString: sqlite3_errmsg(db))) }
            var row: [String: Any] = [:]
            for i in cols.indices {
                let n = Int32(i)
                switch sqlite3_column_type(s, n) {
                case SQLITE_INTEGER: row[cols[i]] = sqlite3_column_int64(s, n)
                case SQLITE_TEXT: if let v = sqlite3_column_text(s, n) { row[cols[i]] = String(cString: v) }
                default: break
                }
            }
            result.append(row)
        }
    }
    private func decode(_ row: [String: Any], _ map: [String: [String]]) -> [String: String] {
        var r: [String: String] = [:]
        for c in Self.morph {
            if let v = row[c] as? Int64, let n = map[c], v >= 0, v < Int64(n.count) { r[c] = n[Int(v)] }
        }
        return r
    }
    private func key(_ morph: [String: String]) -> [String] { Self.morph.map { morph[$0] ?? "" } }
    private func list<T: Decodable>(_ raw: Any?, _ t: T.Type, _ fallback: T) -> T {
        guard let s = raw as? String, let v = try? JSONDecoder().decode(t, from: Data(s.utf8)) else { return fallback }
        return v
    }
    private static func combines(
        _ fn: [String: Bool], _ mo: [String: String], _ flags: [String: Bool], _ lex: String?, _ pre: String,
        _ first: Character, _ medieval: Bool, _ rabbinic: Bool
    ) -> Bool {
        if flags["inversive_vav"] == true { return false }
        guard let final = pre.last else { return true }
        let d = fn["def"] == true
        let r = fn["rel"] == true
        let i = fn["interrog"] == true
        let pos = mo["pos"]
        let tense = mo["tense"]
        let person = mo["person"]
        let construct = mo["status"] == "CONSTRUCT" || mo["status"] == "ABSOLUTECONSTRUCT"
        let onlyConstruct = mo["status"] == "CONSTRUCT"
        let suffix = mo["suffix_function"] != nil
        if final == "ו" { return true }
        if final == "ה" {
            if !(d || i || r) { return false }
            if r && !d && !i && pre.count > 1 && pre.dropLast().last != "ו" { return false }
            if i && !d && pre.count > 1 { return false }
            let present = pos == "VERB" && tense == "PRESENT"
            if r && !d && !present { return false }
            if d && present { return false }
        }
        if pos == "COPULA" {
            if ["אֵין", "לֵית"].contains(lex ?? "") && (final == "ה" || final == "ק" || d) { return false }
            if ["היי", "הוּא"].contains(lex ?? "") && !"שוד".contains(final) { return false }
            return true
        }
        if pos == "SHEL_PREP" { return !(d || final == "ק") }
        if pos == "PROPERNAME" { return !d }
        if pos == "NOUN" || (pos == "VERB" && tense == "PRESENT") {
            if onlyConstruct || suffix {
                if final == "ק" { return false }
                if d {
                    if pos == "NOUN" || !suffix { return false }
                    if final != "ה" { return false }
                }
            } else if pos == "NOUN" && final == "ק" {
                return false
            }
            return true
        }
        if pos == "ADJECTIVE" && final == "ק" { return false }
        if pos == "VERB" && ["PAST", "FUTURE"].contains(tense ?? "") {
            if medieval && final == "כ" { return !d }
            if rabbinic && person == "3" && "כלב".contains(final) { return !d }
            return "שדה".contains(final) && !d
        }
        if pos == "VERB" && tense == "IMPERATIVE" { return false }
        if pos == "VERB" && tense == "TOINFINITIVE" && first == "ל" {
            if !medieval && !rabbinic && final == "ב" { return !d }
            if rabbinic && final == "כ" && !suffix { return !d }
            return "משדה".contains(final) && !d
        }
        if pos == "VERB" && tense == "TOINFINITIVE" { return !"קא".contains(final) && !d }
        return !(d && (suffix || construct || (pos == "VERB" && tense == "BAREINFINITIVE")))
    }

    public func options(_ query: String, genre: String = "Modern") throws -> [Analysis] {
        lock.lock()
        defer { lock.unlock() }
        guard !query.isEmpty, query.count <= 100 else { return [] }
        let aramaic = ["Rabbinic", "Talmud"].contains(genre)
        let medieval = ["MedievalPoetry", "CombinedPoetry"].contains(genre)
        let rabbinic = ["Rabbinic", "Talmud", "PreModern"].contains(genre)
        let modern = ["Modern", "PreModern"].contains(genre)
        var segments = [("", query)]
        for n in 1...6 where n < query.count {
            let pre = String(query.prefix(n))
            let rest = String(query.dropFirst(n))
            guard prefixes[pre] != nil else { continue }
            if !aramaic && pre.contains(where: { "דאק".contains($0) }) { continue }
            if !rabbinic && zip(pre, pre.dropFirst()).contains(where: { "בכל".contains($0.0) && $0.1 == "ה" }) {
                continue
            }
            segments.append((pre, rest))
        }
        var grouped: [Key: [Analysis]] = [:]
        var order: [Key] = []
        for (pre, wordform) in segments {
            let rows = try Self.rows(
                db,
                "SELECT * FROM words WHERE id IN (SELECT id FROM words WHERE word=? UNION SELECT id FROM words WHERE haser=? UNION SELECT id FROM alt WHERE form=?) ORDER BY id",
                [wordform, wordform, wordform])
            if rows.isEmpty { continue }
            var anchors: [[String]: Set<String>] = [:]
            for row in try Self.rows(db, "SELECT * FROM attested WHERE wordform=? AND prefix=?", [wordform, pre]) {
                let mo = decode(row, anchorFeatures)
                let gs = list(row["genres"], [Int].self, [])
                anchors[key(mo), default: []].formUnion(
                    gs.compactMap { genreNames.indices.contains($0) ? genreNames[$0] : nil })
            }
            for row in rows {
                guard let id = row["id"] as? Int64, let lemma = row["lemma_id"] as? Int64,
                    let word = row["word"] as? String
                else { throw Failure.schema }
                let mo = decode(row, features)
                let flags = Dictionary(uniqueKeysWithValues: Self.flags.map { ($0, (row[$0] as? Int64 ?? 0) != 0) })
                let forms = list(row["maleh_forms"], [String].self, [])
                let haser = row["haser"] as? String
                let lex = row["lex"] as? String
                let gs = anchors[key(mo)] ?? []
                let spelling = wordform == word ? "real_maleh" : wordform == haser ? "haser" : "alt_maleh"
                let fns: [[String: Bool]?]
                if pre.isEmpty {
                    fns = [nil]
                } else {
                    if pre.contains("ק") && flags["aramaic"] != true { continue }
                    fns = (prefixes[pre]?.fns ?? []).filter {
                        Self.combines($0, mo, flags, lex, pre, wordform.first!, medieval, rabbinic)
                    }.map { Optional($0) }
                }
                for fn in fns {
                    let rare = mo["pos"] == "VERB" && (mo["tense"] == "BAREINFINITIVE" || mo["suffix_function"] != nil)
                    let rank: [Bool] = [
                        gs.contains(genre), fn?["interrog"] != true,
                        genre == "MedievalPoetry" || flags["poetry"] != true,
                        genre != "PreModern" && flags["pre_modern_form"] != true,
                        !(genre == "Modern" && flags["rabbinic"] == true),
                        modern && (flags["tanakh"] != true || mo["pos"] == "PROPERNAME"),
                        modern && (wordform == word || forms.contains(wordform)),
                        !rare && prefixes[pre]?.rare[genre] != true, !(modern && flags["aramaic"] == true),
                        flags["artificial"] != true,
                    ]
                    let a = Analysis(
                        id: id, lemmaID: lemma, prefix: pre, wordform: wordform, word: word, haser: haser,
                        malehForms: forms, lex: lex, lexMaleh: row["lex_maleh"] as? String,
                        root: row["root"] as? String, morphology: mo, flags: flags, function: fn, genres: gs.sorted(),
                        spelling: spelling, rank: rank.map { $0 ? 1 : 0 })
                    let k = Key(prefix: pre, wordform: wordform, lemma: lemma, morph: key(mo))
                    if grouped[k] == nil { order.append(k) }
                    grouped[k, default: []].append(a)
                }
            }
        }
        var all: [Analysis] = []
        var seen = Set<String>()
        for k in order {
            let group = grouped[k]!
            let alt = group.contains { $0.function?["interrog"] != true }
            for a in group where !(alt && a.function?["interrog"] == true) {
                let f =
                    a.function?.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",") ?? "-"
                let identity = "\(a.prefix)|\(a.id)|\(f)"
                if seen.insert(identity).inserted { all.append(a) }
            }
        }
        return all.sorted { $1.rank.lexicographicallyPrecedes($0.rank) }
    }
}
