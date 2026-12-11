import Testing

@testable import KeyboardCore

struct HanlinWeightedHebrewTests {
    private func packed(_ records: [String]) -> Bytes {
        var offsets = [0]
        var data: [UInt8] = []
        let rows = records.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        for row in rows {
            data += Array(row.utf8)
            offsets.append(data.count)
        }
        func u32(_ value: Int) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        return Bytes(Array("HXC2".utf8) + u32(rows.count) + offsets.flatMap(u32) + data)
    }

    private func index() throws -> CorpusContextIndex {
        try #require(
            CorpusContextIndex(
                bytes: packed([
                    "@modern\t10000\t1", "@torah\t10000\t1", "@aramaic\t10000\t1",
                    "modern|לכתוב\t100\t3\tהודעה\t75\tמכתב\t20\tמילים\t5",
                    "modern|רוצה לכתוב\t40\t2\tמכתב\t35\tהודעה\t5",
                    "torah|רב\t80\t3\tאשי\t55\tיהודה\t20\tהונא\t5",
                    "aramaic|תא\t200\t2\tשמע\t185\tחזי\t15",
                    "modern|תא\t30\t2\tדואר\t25\tמטען\t5",
                    "modern|נשבר\t2\t1\tתקול\t9",
                ])))
    }

    private func corrector() throws -> Corrector {
        let counts: [(word: String, count: Double)] = [
            ("אני", 100), ("רוצה", 80), ("לכתוב", 50), ("הודעה", 40), ("מכתב", 30), ("מילים", 25),
            ("מקלדת", 20), ("שלום", 80), ("צריך", 60), ("צריכה", 30), ("נדבר", 20),
            ("תא", 10), ("דואר", 20), ("מטען", 20), ("שמע", 20), ("חזי", 10),
            ("רב", 25), ("אשי", 10), ("יהודה", 20), ("הונא", 10), ("לומד", 25), ("לומדת", 15),
        ]
        return Corrector(source: Lexicon(counts: counts), corpusContext: try index())
    }

    @Test func weightedFormatAndMalformedRows() throws {
        let c = try index()
        #expect(c.isWeighted)
        #expect(c.evidence(for: "modern|נשבר") == nil)
        #expect(c.predictions(for: "modern|לִכְתּוֹב") == ["הודעה", "מכתב", "מילים"])
        let distribution = c.hebrewDistribution(keys: ["לכתוב", "רוצה לכתוב"])
        #expect((distribution["מכתב"] ?? 0) > (distribution["הודעה"] ?? 0))
        #expect(distribution.values.reduce(0, +) <= 1.0000001)
    }

    @Test func contextAndDomainChangeCandidateRanking() throws {
        let c = try corrector()
        #expect(c.predictions(after: "לכתוב", earlier: "רוצה", context: "אני רוצה לכתוב ").first?.text == "מכתב")
        #expect(c.predictions(after: "רב", earlier: nil, context: "רב ").first?.text == "אשי")
        #expect(c.predictions(after: "תא", earlier: nil, context: "תא ").contains { $0.text == "שמע" })
    }

    @Test func prefixesStayExactAndLiteralIsPreserved() throws {
        let c = try corrector()
        let result = c.suggestions(
            for: TypedWord("לו", previous: "אני"), context: "אני ", correcting: true, applying: false, guessing: true)
        #expect(result.first?.text == "לו")
        #expect(result.dropFirst().contains { $0.text == "לומד" })
        #expect(result.dropFirst().allSatisfy { $0.text.hasPrefix("לו") })
        #expect(c.correction(for: TypedWord("מקלדת")) == nil)
    }

    @Test func duplicateAndFinalFormsAndExplicitReplacement() throws {
        let c = try corrector()
        #expect(c.correction(for: TypedWord("מקלדתת")) == "מקלדת")
        #expect(c.correction(for: TypedWord("שלומ")) == "שלום")
        c.replacements["מק"] = "מקלדת שלי"
        let result = c.suggestions(for: TypedWord("מק"), context: "", correcting: true, applying: true, guessing: true)
        #expect(result.dropFirst().first?.text == "מקלדת שלי")
        #expect(result.dropFirst().first?.kind == .correction)
    }

    @Test func olderCorpusContributesWithoutDisplacingLearnedWords() throws {
        let source = try corrector()
        var bytes = Array(packed(["רוצה לכתוב\tהודעה\tמכתב\tמילים"]).map { $0 })
        bytes[3] = 49  // HXC1
        let old = try #require(CorpusContextIndex(bytes: Bytes(bytes)))
        let c = Corrector(source: source.source, corpusContext: source.corpusContext, legacyHebrewCorpus: old)
        let context = "אני רוצה לכתוב "
        let ranked = c.predictions(after: "לכתוב", earlier: "רוצה", context: context)
        #expect(ranked.count == 3)
        #expect(ranked.first?.text == "הודעה")
        #expect(
            c.snapshot().predictions(after: "לכתוב", earlier: "רוצה", context: context).map(\.text)
                == ranked.map(\.text))
        for _ in 0..<8 { c.record("מילים", after: "לכתוב", earlier: "רוצה") }
        #expect(c.predictions(after: "לכתוב", earlier: "רוצה", context: context).first?.text == "מילים")
    }

    @Test func learningSurvivesSnapshotAndBeatsCorpus() throws {
        let c = try corrector()
        for _ in 0..<8 { c.record("מילים", after: "לכתוב", earlier: "רוצה") }
        let result = c.predictions(after: "לכתוב", earlier: "רוצה", context: "אני רוצה לכתוב ")
        #expect(result.first?.text == "מילים")
        #expect(
            c.snapshot().predictions(after: "לכתוב", earlier: "רוצה", context: "אני רוצה לכתוב ").map(\.text)
                == result.map(\.text))
    }
}
