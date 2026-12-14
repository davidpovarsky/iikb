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
        let original = try indexedModel("modern")
        let conversation = try indexedModel("conversation")
        let native = try indexedModel("modern", coldPredictionModel: conversation)
        func make(_ policy: HebrewFusionPolicy) -> Corrector {
            Corrector(
                source: source, corpusContext: corpus, hebrewValidity: validity,
                hebrewAdditionalCorpus: extra,
                hebrewContextSupplement: policy == .calibrated ? native : original,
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

    @Test func conversationProposalsAreBoundedAndSeparateFromTyping() throws {
        let original = try indexedModel("modern")
        let conversation = try indexedModel("conversation")
        let combined = try indexedModel("modern", coldPredictionModel: conversation)
        #expect(conversation.order == 5)
        var added = Set<String>()
        for context in ["<s>", "אני", "אתה", "אנחנו", "אפשר", "מתי"] {
            let prior = original.continuations(context: context, limit: 12)
            let modern = conversation.continuations(context: context, limit: 12)
            let cold = combined.coldContinuations(context: context, limit: 24)
            #expect(Set(cold) == Set(prior).union(modern))
            #expect(cold.count <= 24 && Set(cold).count == cold.count)
            #expect(combined.continuations(context: context, limit: 12) == prior)
            #expect(combined.coldContinuations(context: context, limit: 0).isEmpty)
            #expect(combined.coldContinuations(context: context, limit: 3).count <= 3)
            for word in modern {
                #expect(
                    combined.probability(context: context, word: word)
                        == conversation.probability(context: context, word: word))
                #expect(combined.lift(context: context, word: word) == original.lift(context: context, word: word))
            }
            added.formUnion(Set(modern).subtracting(prior))
        }
        // The second resource must contribute actual new native proposals, not just a new scorer.
        #expect(!added.isEmpty)
        #expect(combined.coldContinuations(context: String(repeating: "x", count: 513), limit: 24).isEmpty)
    }

    private func indexedModel(_ register: String, coldPredictionModel: KenLMHebrew? = nil) throws -> KenLMHebrew {
        let directory = try #require(ProcessInfo.processInfo.environment["NIV_LANGUAGE_RESOURCES"])
        let folder = URL(fileURLWithPath: directory)
        let data = try NSData(
            contentsOf: folder.appendingPathComponent("he-\(register)-kenlm.contexts"), options: .mappedIfSafe)
        let bytes = Bytes(UnsafeRawBufferPointer(start: data.bytes, count: data.length), owner: data)
        let proposals = try #require(CorpusContextIndex(bytes: bytes))
        return try #require(
            KenLMHebrew(
                url: folder.appendingPathComponent("he-\(register).klm"),
                proposals: proposals, coldPredictionModel: coldPredictionModel))
    }
}
