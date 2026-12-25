import Foundation
import KeyboardCore
import KeyboardStore
import Observation

/// Your `Vocabulary`, put on every dictation before it's typed, kept in the app's own container as vocabulary.json, and
/// copied for the keyboard's own dictations (`VocabularyFeed`).
@Observable final class VoiceVocabulary {
    static let shared = VoiceVocabulary()

    private(set) var vocabulary: Vocabulary
    @ObservationIgnored private let file = StoredFile<Vocabulary>(
        URL.applicationSupportDirectory.appending(path: "vocabulary.json"))

    private init() {
        vocabulary = file.read().value ?? Vocabulary()
        VocabularyFeed.share(Vocabulary(vocabulary.terms))
    }

    func set(_ terms: [Vocabulary.Term]) {
        update { $0.terms = terms }
    }

    func suggestedFixes(in transcripts: [Transcript]) async -> [DictationFix] {
        let outcomes = transcripts.compactMap { transcript -> DictationDraft.Outcome? in
            guard transcript.typed, let field = transcript.field,
                field.kind == nil || field.kind == InputKind.text.rawValue,
                field.content == nil || field.content == InputContent.other.rawValue
            else { return nil }
            return DictationDraft.Outcome(
                id: transcript.id.uuidString, typed: field.typed, final: field.final, sent: field.sent,
                uncertain: field.uncertain ?? false, kind: .text)
        }
        return await Task.detached(priority: .utility) { [vocabulary] in
            vocabulary.suggestedFixes(from: outcomes)
        }.value
    }

    @discardableResult func update(_ change: (inout Vocabulary) -> Void) -> Bool {
        var next = vocabulary
        change(&next)
        guard next != vocabulary, file.save(next) else { return false }
        vocabulary = next
        VocabularyFeed.share(Vocabulary(next.terms))
        Backup.syncApp()
        return true
    }
}
