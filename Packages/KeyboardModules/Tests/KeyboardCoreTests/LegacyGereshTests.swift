import Testing

@testable import KeyboardCore

struct LegacyGereshTests {
    private func pack(_ rows: [String], header: String = "HXC2") -> Bytes {
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        var offsets = [0]
        var body: [UInt8] = []
        for row in rows.sorted(by: { $0.utf8.lexicographicallyPrecedes($1.utf8) }) {
            body += row.utf8
            offsets.append(body.count)
        }
        return Bytes(Array(header.utf8) + u32(rows.count) + offsets.flatMap(u32) + body)
    }

    @Test func legacyTerminalPositionsAreIndependent() throws {
        let bytes = pack([
            "modern|ג'\t3\t1\tאחד\t3",
            "torah|<s> ג'\t3\t1\tשניים\t3",
            "aramaic|א' ב' ג'\t3\t1\tשלושה\t3",
            "modern|א' ב׳ ג'\t3\t1\tמעורב\t3",
            "modern|א' ב׳\t3\t1\tראשון\t3",
            "modern|א׳ ב'\t3\t1\tשני\t3",
        ])
        let index = try #require(CorpusContextIndex(bytes: bytes, acceptsLegacyGeresh: true))
        for key in ["ג'", "ג׳", "ג’"] {
            #expect(index.predictions(for: "modern|" + key) == ["אחד"])
        }
        #expect(index.predictions(for: "torah|<s> ג׳") == ["שניים"])
        #expect(index.predictions(for: "aramaic|א׳ ב׳ ג׳") == ["שלושה"])
        #expect(index.predictions(for: "modern|א׳ ב׳ ג׳") == ["מעורב"])
        #expect(index.predictions(for: "modern|א׳ ב׳") == ["ראשון"])
        #expect(index.predictions(for: "torah|ג׳").isEmpty)
    }

    @Test func canonicalRowsHaveAbsolutePrecedence() throws {
        let bytes = pack([
            "modern|א'\t9\t1\tישן\t9",
            "modern|א׳\t2\t1\tחדש\t2",
            "modern|ב'\t9\t1\tישן\t9",
            "modern|ב׳",
            "modern|ג'\t9\t1\tישן\t9",
            "modern|ג׳\t2\t1\tפגום\t9",
        ])
        let index = try #require(CorpusContextIndex(bytes: bytes, acceptsLegacyGeresh: true))
        #expect(index.predictions(for: "modern|א'") == ["חדש"])
        #expect(index.evidence(for: "modern|א׳")?.support == 2)
        #expect(index.predictions(for: "modern|ב'").isEmpty)
        #expect(index.predictions(for: "modern|ג'").isEmpty)
    }

    @Test func onlyOptedInWeightedDomainKeysQualify() throws {
        let keys = ["modern|ג'ון", "modern|אב 2'", "modern|א ב ג ד'", "@modern|ג'", "other|ג'", "ג'"]
        let bytes = pack((keys + ["modern|ג'"]).map { $0 + "\t3\t1\tהמשך\t3" })
        let index = try #require(CorpusContextIndex(bytes: bytes, acceptsLegacyGeresh: true))
        for key in keys {
            #expect(index.predictions(for: key).isEmpty)
        }
        let ordinary = try #require(CorpusContextIndex(bytes: bytes))
        #expect(ordinary.predictions(for: "modern|ג׳").isEmpty)
        let legacy = pack(["modern|ג'\tהמשך", "modern|א׳\tתקין"], header: "HXC1")
        let unweighted = try #require(CorpusContextIndex(bytes: legacy, acceptsLegacyGeresh: true))
        #expect(unweighted.predictions(for: "modern|ג׳").isEmpty)
        #expect(unweighted.predictions(for: "modern|א'") == ["תקין"])
    }
}
