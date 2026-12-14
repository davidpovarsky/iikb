import Foundation
import NivNativeAdapter
import Testing

@testable import KeyboardCore

@Suite(.serialized)
struct HebrewContextProbabilityTests {
    private func model(_ register: String = "modern") throws -> KenLMHebrew {
        let directory = try #require(ProcessInfo.processInfo.environment["NIV_LANGUAGE_RESOURCES"])
        return try #require(
            KenLMHebrew(url: URL(fileURLWithPath: directory).appendingPathComponent("he-\(register).klm")))
    }

    @Test func originalModelsProvideFiniteConditionalEvidence() throws {
        for (register, context, word) in [("modern", "חברי", "הכנסת"), ("sacred", "אמר", "רב")] {
            let model = try model(register)
            #expect(model.order == 5)
            let probability = try #require(model.probability(context: context, word: word))
            #expect(probability.isFinite && probability > 0 && probability <= 1)
            #expect(model.lift(context: context, word: word) > 0)
        }
    }

    @Test func unavailableOrUnusableContextFailsClosed() throws {
        let model = try model()
        for context in [
            "", "   ", "zzzzunknowncontext", "אני zzzzunknowncontext",
            "א ב ג ד ה", String(repeating: "x", count: 513), "אני\0חברי",
        ] {
            #expect(model.probability(context: context, word: "הכנסת") == nil)
        }
        #expect(model.probability(context: "חברי", word: "zzzzunknowntarget") == 0)
        for word in ["", String(repeating: "x", count: 193), "הכנסת\0שלום"] {
            #expect(model.probability(context: "חברי", word: word) == nil)
        }
    }

    @Test func unknownTokenCannotCarryEarlierContextIntoAUsableSuffix() throws {
        let model = try model()
        let suffix = try #require(model.probability(context: "חברי", word: "הכנסת"))
        let reset = try #require(model.probability(context: "אני zzzzunknowncontext חברי", word: "הכנסת"))
        #expect(suffix == reset)
        #expect(model.probability(context: "<s>", word: "אני") != nil)
    }

    @Test func coldModelCannotChangePrefixCorrectionsOrObservedContext() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["NIV_LANGUAGE_RESOURCES"])
        let folder = URL(fileURLWithPath: directory)
        func bytes(_ name: String) throws -> Bytes {
            let data = try NSData(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
            return Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
        }
        let source = try #require(Lexicon(bytes: try bytes("he-mixed-expanded.lexicon")))
        let domain = try #require(Lexicon(bytes: try bytes("he-modern-expanded.lexicon")))
        let corpus = try #require(CorpusContextIndex(bytes: try bytes("he-context-v3.contexts")))
        let extra = try #require(CorpusContextIndex(bytes: try bytes("he-context-expanded.contexts")))
        let validity = try #require(HebrewValidityIndex(bytes: try bytes("he-dicta-valid.words")))
        let native = try model()
        func make(_ policy: HebrewFusionPolicy) -> Corrector {
            Corrector(
                source: source, corpusContext: corpus, hebrewValidity: validity,
                hebrewAdditionalCorpus: extra, hebrewContextSupplement: native,
                hebrewPredictionMode: .modern, hebrewDomainLexicon: domain, hebrewFusionPolicy: policy)
        }
        for (context, target) in [("חברי ", "הכנסת"), ("אני חוזר ", "הביתה"), ("שלחתי ", "הודעה")] {
            let previous = Words.context(before: context[context.endIndex...], in: context)
            let reference = make(.unified)
            let candidate = make(.calibrated)
            for prefix in ["הכ", "מק", "אנ", "הכנססת", "מקלדט", "אניי"] {
                let typed = TypedWord(prefix, previous: previous.previous)
                #expect(
                    candidate.suggestions(for: typed, context: context, correcting: true, guessing: true)
                        == reference.suggestions(for: typed, context: context, correcting: true, guessing: true))
                #expect(
                    candidate.correction(for: typed, context: context)
                        == reference.correction(for: typed, context: context))
            }
            reference.record(target, after: previous.previous, earlier: previous.earlier)
            candidate.record(target, after: previous.previous, earlier: previous.earlier)
            #expect(
                candidate.predictions(after: previous.previous, earlier: previous.earlier, context: context)
                    == reference.predictions(after: previous.previous, earlier: previous.earlier, context: context))
        }
        let context = "סינתטיקומחשבדמה "
        let previous = Words.context(before: context[context.endIndex...], in: context)
        #expect(native.probability(context: context, word: "הכנסת") == nil)
        #expect(
            make(.calibrated).predictions(after: previous.previous, earlier: previous.earlier, context: context)
                == make(.unified).predictions(after: previous.previous, earlier: previous.earlier, context: context))
    }
}
