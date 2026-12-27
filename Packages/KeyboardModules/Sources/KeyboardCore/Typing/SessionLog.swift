public struct SessionLog: Codable, Sendable {
    public static let most = 20_000

    public final class Clock: Sendable {
        let origin: Double
        let seconds: @Sendable () -> Double

        public init(seconds: @escaping @Sendable () -> Double) {
            self.seconds = seconds
            origin = seconds()
        }

        public func milliseconds(_ time: Double) -> Double { (time - origin) * 1000 }
        public var now: Double { milliseconds(seconds()) }
    }

    public enum Layout: String, Codable, Sendable { case phone, iPad, floating }
    public enum Ignored: String, Codable, Sendable { case stale, missing }
    public enum Source: String, Codable, Sendable { case local, cloud }

    public struct Touch: Codable, Sendable {
        public var downMS: Double?
        public var upMS: Double?
        public var downLateMS: Double?
        public var upLateMS: Double?
        public var mainMS: Double?

        public init(downMS: Double, downLateMS: Double) {
            self.downMS = downMS
            self.downLateMS = downLateMS
        }
    }

    public struct Ranking: Codable, Sendable {
        public var step: Int?
        public var requestedMS: Double?
        public var startedMS: Double?
        public var finishedMS: Double?
        public var receivedMS: Double?
        public var checkerMS: Double?
        public var used: Bool?
    }

    final class Identity: Sendable {}
    let identity = Identity()

    struct JobTiming: Sendable {
        let identity: Identity
        let clock: Clock
        var sample: Ranking
    }

    public var build = ""
    public var startedAt: String?
    public var model: String?
    public var iOS: String?
    public var layout: Layout?
    public var checkerPreparationMS: Double?
    public internal(set) var rankings: [Ranking]?
    public private(set) var clock: Clock?
    public internal(set) var steps: [Step] = []
    var isOpen = false
    var seen = Seen()

    public init(build: String = "", clock: Clock? = nil) {
        self.clock = clock
        self.build = build
    }

    private enum CodingKeys: String, CodingKey {
        case build, steps, startedAt, model, iOS, layout, rankings, checkerPreparationMS
    }

    private var compact = false

    public func compacted() -> Self {
        var result = self
        result.compact = true
        return result
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(build, forKey: .build)
        try fields.encodeIfPresent(startedAt, forKey: .startedAt)
        try fields.encodeIfPresent(model, forKey: .model)
        try fields.encodeIfPresent(iOS, forKey: .iOS)
        try fields.encodeIfPresent(layout, forKey: .layout)
        try fields.encodeIfPresent(rankings, forKey: .rankings)
        try fields.encodeIfPresent(checkerPreparationMS, forKey: .checkerPreparationMS)
        var items = fields.nestedUnkeyedContainer(forKey: .steps)
        var previous: TypingMemory?
        for var step in steps {
            if compact, let memory = step.words?.memory {
                if let previous { step.words?.delta = MemoryDelta(previous: previous, current: memory) }
                previous = memory
            }
            try items.encode(step)
        }
    }

    public var isFull: Bool { steps.count >= Self.most }

    public struct Step: Codable, Sendable {
        public var input: Input
        public var timeMS: Double?
        public var touch: Touch?
        public var ignored: Ignored?
        public var barSource: Source?
        public var stale: Bool?
        public var corrections: Int?
        public var undos: Int?
        public var setup: Setup?
        public var words: Words?
        public var reads: [Window]?
        public var edits: [Edit]?
        public var bar: Bar?

        public init(
            _ input: Input, setup: Setup? = nil, words: Words? = nil, reads: [Window]? = nil, edits: [Edit]? = nil,
            bar: Bar? = nil
        ) {
            self.input = input
            self.setup = setup
            self.words = words
            self.reads = reads
            self.edits = edits
            self.bar = bar
        }
    }

    public enum Input: Codable, Sendable {
        case event(KeyboardEvent)
        case action(KeyAction, tap: Tap?)
        case deleteWord
        case pick(Suggestion)
        case pickEmoji(String)
        case host
        case grid(KeyGrid)
        case traits(InputTraits)
        case app(String?)
        case endSession, finishWord, leaveField, ranked
    }

    public struct Window: Codable, Sendable, Hashable {
        public var before: String?
        public var selected: String?
        public var after: String?

        public init(before: String?, selected: String?, after: String?) {
            self.before = before
            self.selected = selected
            self.after = after
        }
    }

    public enum Edit: Codable, Sendable, Hashable {
        case delete(Int)
        case insert(String)
        case move(Int)
    }

    public struct Bar: Codable, Sendable, Hashable {
        public var words: [Suggestion]
        public var emoji: [String]
    }

    public struct Setup: Codable, Sendable, Hashable {
        public var settings: KeyboardSettings
        public var region: Region
        public var snippets: [Snippet]
        public var emoji: EmojiHistory
        public var emojiApp: String?
        public var skinTone: SkinTone?
        public var catalog: Bool
        public var swipe: Bool?
        public var defers: Bool
    }

    public struct Words: Codable, Sendable {
        public var lexicon: Model?
        public var network: Model?
        public var memory: TypingMemory
        public var names: [String: String]
        public var replacements: [String: String]
        public var app: String?
        public var grid: KeyGrid
        fileprivate var delta: MemoryDelta?

        private enum CodingKeys: CodingKey { case lexicon, network, memory, names, replacements, app, grid }
        private enum DeltaKey: CodingKey { case memoryDelta }

        public func encode(to encoder: any Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encodeIfPresent(lexicon, forKey: .lexicon)
            try fields.encodeIfPresent(network, forKey: .network)
            try fields.encode(names, forKey: .names)
            try fields.encode(replacements, forKey: .replacements)
            try fields.encodeIfPresent(app, forKey: .app)
            try fields.encode(grid, forKey: .grid)
            if let delta {
                var patch = encoder.container(keyedBy: DeltaKey.self)
                try patch.encode(delta, forKey: .memoryDelta)
            } else {
                try fields.encode(memory, forKey: .memory)
            }
        }
    }

    public struct Model: Codable, Sendable, Hashable {
        public var size: Int
        public var personal: Bool

        public init(size: Int, personal: Bool = false) {
            self.size = size
            self.personal = personal
        }
    }

    struct Seen: Sendable {
        var setup: Setup?
        var corrector: ObjectIdentifier?
        var version = 0
        var request: Ranking?
        var corrected = 0
        var undone = 0
        var source: Source?
        var bar: Bar?
    }

    mutating func note(read window: Window) {
        guard isOpen else { return }
        steps[steps.count - 1].reads = (steps[steps.count - 1].reads ?? []) + [window]
    }

    mutating func note(_ edit: Edit) {
        guard isOpen else { return }
        steps[steps.count - 1].edits = (steps[steps.count - 1].edits ?? []) + [edit]
    }
}

extension SessionLog.Window {
    init(_ document: some TextDocument) {
        before = document.textBeforeInput
        after = document.textAfterInput
        selected = document.selectedText
    }
}

extension TypingEngine {
    var setup: SessionLog.Setup {
        SessionLog.Setup(
            settings: settings, region: region, snippets: snippets, emoji: emojiHistory, emojiApp: emojiHistory.app,
            skinTone: emojiHistory.skinTone, catalog: emojiCatalog != nil, swipe: swipeModel?.decodes,
            defers: defersSuggestions)
    }

    var words: SessionLog.Words? {
        guard let corrector else { return nil }
        return SessionLog.Words(
            lexicon: corrector.lexicon.map { SessionLog.Model(size: $0.bytes.count) },
            network: corrector.network.map { SessionLog.Model(size: $0.bytes.count, personal: $0.personal) },
            memory: corrector.memory, names: corrector.names, replacements: corrector.replacements,
            app: corrector.app, grid: corrector.grid)
    }

    mutating func begins(_ input: SessionLog.Input) -> Bool {
        guard !traits.isPrivate, log?.isOpen == false, log?.isFull == false else { return false }
        let changed = corrector.map { ObjectIdentifier($0) != log?.seen.corrector || $0.version != log?.seen.version }
        let (setup, words) = (setup, changed == true ? words : nil)
        log?.begin(input, setup: setup, words: words, tally: tally)
        return true
    }

    mutating func ends() {
        let (setup, corrector) = (setup, corrector)
        let bar = suggestionsAreStale ? nil : SessionLog.Bar(words: suggestions, emoji: emojiSuggestions)
        let source: SessionLog.Source = localBeforeCloud == nil ? .local : .cloud
        log?.end(setup: setup, corrector: corrector, bar: bar, source: source, tally: tally)
    }

    public mutating func recordTouch(_ touch: SessionLog.Touch, at index: Int) {
        guard !traits.isPrivate, log?.steps.indices.contains(index) == true else { return }
        switch log?.steps[index].input {
        case .event, .action(.layer(.letters), tap: nil):
            log?.steps[index].touch = touch
        default: return
        }
    }

    func rankingTiming() -> SessionLog.JobTiming? {
        guard !traits.isPrivate, let log, !log.isFull, let clock = log.clock, let request = log.seen.request
        else { return nil }
        return SessionLog.JobTiming(identity: log.identity, clock: clock, sample: request)
    }

    mutating func recordRanking(_ job: SuggestionJob, used: Bool) {
        guard !traits.isPrivate, let timing = job.timing, timing.identity === log?.identity,
            log?.isFull == false, (log?.rankings?.count ?? 0) < SessionLog.most
        else { return }
        var result = timing.sample
        result.used = used
        result.receivedMS = timing.clock.now
        if log?.rankings == nil { log?.rankings = [] }
        log?.rankings?.append(result)
    }
}

extension SessionLog {
    mutating func ignore(_ reason: Ignored) {
        guard isOpen else { return }
        steps[steps.count - 1].ignored = reason
    }

    mutating func requestRanking() {
        guard !isFull, let clock else { return }
        seen.request = Ranking(step: isOpen ? steps.indices.last : nil, requestedMS: clock.now)
    }

    mutating func begin(_ input: Input, setup: Setup, words: Words?, tally: TypingTally) {
        let time = clock?.now
        seen.corrected = tally.corrected
        seen.undone = tally.undone
        steps.append(Step(input, setup: setup == seen.setup ? nil : setup, words: words))
        steps[steps.count - 1].timeMS = time
        isOpen = true
    }

    mutating func end(setup: Setup, corrector: Corrector?, bar: Bar?, source: Source, tally: TypingTally) {
        let index = steps.count - 1
        steps[index].stale = bar == nil
        steps[index].corrections = max(0, tally.corrected - seen.corrected)
        steps[index].undos = max(0, tally.undone - seen.undone)
        isOpen = false
        seen.setup = setup
        seen.corrector = corrector.map(ObjectIdentifier.init)
        seen.version = corrector?.version ?? 0
        guard let bar, bar != seen.bar || source != seen.source else { return }
        steps[index].barSource = source
        seen.source = source
        steps[steps.count - 1].bar = bar
        seen.bar = bar
    }
}

extension Language: Codable {
    public init(from decoder: any Swift.Decoder) throws {
        self = .named(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Swift.Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

extension TextStyle: Codable {
    public init(from decoder: any Swift.Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let style = Self.all.first(where: { $0.name == name }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: name))
        }
        self = style
    }

    public func encode(to encoder: any Swift.Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

extension OneHanded: Codable {}
extension Panel: Codable {}
extension SkinTone: Codable {}
extension ThemeName: Codable {}
extension StopAnimation: Codable {}
extension ThemeAppearance: Codable {}
extension LeadingButton: Codable {}
extension BottomKey: Codable {}
extension DictationStyle: Codable {}
extension DictationLists: Codable {}
extension DictationEditing: Codable {}
extension DictationTextMode: Codable {}
extension SnippetExpansion: Codable {}
extension EmojiGrid: Codable {}
extension GlobeKey: Codable {}
extension ClipboardLength: Codable {}
extension CharacterPreview: Codable {}
extension HapticFeedback: Codable {}
extension KeySpacing: Codable {}
extension KeyRoundness: Codable {}
extension Currency: Codable {}
