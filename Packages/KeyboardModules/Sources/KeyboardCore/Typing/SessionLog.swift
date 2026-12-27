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
    private(set) var identity = Identity()

    public final class Segment: Codable, Sendable {
        public let recording: String
        public let number: Int
        public let offset: Int
        public let setup: Setup?
        public let words: Words?

        init(_ recording: String, number: Int = 0, offset: Int = 0, setup: Setup? = nil, words: Words? = nil) {
            self.recording = recording
            self.number = number
            self.offset = offset
            self.setup = setup
            var opening = words
            opening?.memory = TypingMemory()
            self.words = opening
        }
    }

    public private(set) var segment: Segment?
    private var save: (@Sendable (SessionLog) -> Void)?
    public var nextStep: Int { (segment?.offset ?? 0) + steps.count + (cut == nil ? 0 : 1) }

    /// What the log may hold in the memory iOS leaves the keyboard. iOS ends a keyboard past its limit, and typing
    /// comes before its log.
    public enum Room: Sendable {
        case none, typing, all

        /// `available` is in bytes, 0 where iOS doesn't say (the simulator). With some 3,500 learned words the log added
        /// 18 to 24 MiB at its peak on Linux, and about 1 without them (2026-12-27).
        public init(available: Int) {
            switch available {
            case 0, (40 << 20)...: self = .all
            case (16 << 20)...: self = .typing
            default: self = .none
            }
        }
    }

    private var room: @Sendable () -> Room = { .all }

    public mutating func segmenting(
        recording: String, save: @escaping @Sendable (SessionLog) -> Void,
        room: @escaping @Sendable () -> Room = { .all }
    ) {
        segment = Segment(recording)
        self.room = room
        self.save = save
        switch room() {
        case .all: break
        case .typing: budget?.snapshots = 0
        case .none: stopForMemory()
        }
    }

    /// Saves what's recorded, without its learned words so that the save itself stays small, and records nothing more.
    public mutating func stopForMemory() {
        guard save != nil else { return }
        // A step still going on would be replayed as if nothing came after what it did so far.
        if isOpen { steps.removeLast() }
        isOpen = false
        cut = .memory
        let last = withoutMemory()
        steps = []
        rankings = nil
        omittedMemorySteps = nil
        seen = Seen()
        last.save?(last)
        save = nil
    }

    private func withoutMemory() -> Self {
        var result = self
        result.omittedMemorySteps = nil
        for index in steps.indices where steps[index].words != nil {
            result.steps[index].words?.memory = TypingMemory()
            result.omitMemory(at: index)
        }
        return result
    }

    /// Saves what's recorded so far. A keyboard that came and went with nothing typed keeps no file, since its copy of
    /// the learned words would push real typing out of the store.
    public func checkpoint() {
        guard segment?.number != 0 || cut != nil || needsSegment || steps.contains(where: { $0.edits != nil })
        else { return }
        save?(room() == .all ? self : withoutMemory())
    }

    fileprivate var needsSegment: Bool {
        save != nil && Budget().events - (budget?.events ?? 0) >= 192 << 10
    }

    /// Whether the log goes on, in a new segment, or stopped since iOS leaves too little memory.
    fileprivate mutating func advance(setup: Setup, words: Words?) -> Bool {
        guard let segment, save != nil else { return false }
        let room = self.room()
        guard room != .none else {
            stopForMemory()
            return false
        }
        if room == .typing { budget?.snapshots = 0 }
        let offset = nextStep
        checkpoint()
        self.segment = Segment(
            segment.recording, number: segment.number + 1, offset: offset, setup: setup, words: words)
        identity = Identity()
        seen.request = nil
        steps = []
        rankings = nil
        checkerPreparationMS = nil
        omittedMemorySteps = nil
        cut = nil
        budget?.events = Budget().events
        return true
    }

    struct JobTiming: Sendable {
        let identity: Identity
        let clock: Clock
        var sample: Ranking
    }

    public enum Cut: String, Codable, Sendable { case eventBudget, encodedBytes, memory }
    public private(set) var cut: Cut?
    public private(set) var omittedMemorySteps: [Int]?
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
        case segment, build, steps, startedAt, model, iOS, layout, rankings, checkerPreparationMS, cut,
            omittedMemorySteps
    }

    private var compact = false
    private var header = false
    var budget: Budget? = Budget()

    struct Budget: Sendable {
        var events = 1 << 20
        var snapshots = 3 << 20
        var full: Bool { events <= 0 }

        mutating func accepts(_ step: Step) -> Bool {
            events -= step.estimate
            return events >= 0
        }

        mutating func keeps(_ memory: TypingMemory) -> Bool {
            let bytes = MemoryDelta.estimate(memory)
            guard bytes <= 1_350_000, bytes <= snapshots else { return false }
            snapshots -= bytes
            return true
        }
    }

    public func checkpointHeader(omitAllMemory: Bool = false) -> Self? {
        var limit = Budget()
        guard steps.count <= Self.most, (rankings?.count ?? 0) <= (1 << 20) / 256 else { return nil }
        let skipped = Set(omittedMemorySteps ?? [])
        var result = self
        result.header = true
        result.omittedMemorySteps = nil
        for (index, step) in steps.enumerated() {
            guard limit.accepts(step) else { return nil }
            if let words = step.words, omitAllMemory || skipped.contains(index) || !limit.keeps(words.memory) {
                result.omitMemory(at: index)
            }
        }
        return result
    }

    public mutating func cutCheckpoint(at count: Int) {
        cut = .encodedBytes
        omittedMemorySteps?.removeAll { $0 >= count }
        rankings?.removeAll { ($0.step ?? -1) >= count }
    }

    private mutating func omitMemory(at index: Int) {
        if omittedMemorySteps == nil { omittedMemorySteps = [] }
        omittedMemorySteps?.append(index)
    }

    public func compacted() -> Self {
        var result = self
        result.compact = true
        return result
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeIfPresent(segment, forKey: .segment)
        try fields.encode(build, forKey: .build)
        try fields.encodeIfPresent(cut, forKey: .cut)
        try fields.encodeIfPresent(omittedMemorySteps, forKey: .omittedMemorySteps)
        try fields.encodeIfPresent(startedAt, forKey: .startedAt)
        try fields.encodeIfPresent(model, forKey: .model)
        try fields.encodeIfPresent(iOS, forKey: .iOS)
        try fields.encodeIfPresent(layout, forKey: .layout)
        try fields.encodeIfPresent(rankings, forKey: .rankings)
        try fields.encodeIfPresent(checkerPreparationMS, forKey: .checkerPreparationMS)
        guard !header else { return }
        var items = fields.nestedUnkeyedContainer(forKey: .steps)
        try visitSteps(compact: compact) { try items.encode($0) }
    }

    public func visitSteps(compact: Bool, _ body: (Step) throws -> Void) rethrows {
        var previous: TypingMemory?
        let skipped = Set(omittedMemorySteps ?? [])
        for (index, original) in steps.enumerated() {
            var step = original
            if let memory = step.words?.memory {
                if skipped.contains(index) {
                    step.words?.memory = previous ?? TypingMemory()
                    step.words?.repeatMemory = compact && previous != nil
                } else if compact, let previous {
                    step.words?.delta = MemoryDelta(previous: previous, current: memory)
                }
                previous = step.words?.memory
            }
            try body(step)
        }
    }

    public var isFull: Bool {
        cut == .memory || budget != nil && save == nil && (steps.count >= Self.most || budget?.full == true)
    }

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
        fileprivate var repeatMemory = false
        private enum DeltaKey: CodingKey { case memoryDelta }

        private enum CodingKeys: CodingKey { case lexicon, network, memory, names, replacements, app, grid }

        public func encode(to encoder: any Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encodeIfPresent(lexicon, forKey: .lexicon)
            try fields.encodeIfPresent(network, forKey: .network)
            try fields.encode(names, forKey: .names)
            try fields.encode(replacements, forKey: .replacements)
            try fields.encodeIfPresent(app, forKey: .app)
            try fields.encode(grid, forKey: .grid)
            if repeatMemory {
                var patch = encoder.container(keyedBy: DeltaKey.self)
                try patch.encode([String: Int](), forKey: .memoryDelta)
            } else if let delta {
                try delta.encode(to: encoder)
            } else {
                try fields.encode(memory, forKey: .memory)
            }
        }
    }

    public struct Model: Codable, Sendable, Hashable {
        public var size: Int
        public var personal: Bool
        public var corpus: Bool?

        public init(size: Int, personal: Bool = false, corpus: Bool? = nil) {
            self.size = size
            self.personal = personal
            self.corpus = corpus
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

extension SessionLog.Step {
    fileprivate var estimate: Int {
        var bytes = 1024
        for read in reads ?? [] {
            bytes += 64 + (read.before?.utf8.count ?? 0)
            bytes += (read.selected?.utf8.count ?? 0) + (read.after?.utf8.count ?? 0)
        }
        for edit in edits ?? [] {
            bytes += 32
            if case .insert(let text) = edit { bytes += text.utf8.count }
        }
        for word in bar?.words ?? [] { bytes += word.logBytes }
        for emoji in bar?.emoji ?? [] { bytes += emoji.utf8.count + 8 }
        if let setup {
            bytes += 8192
            for snippet in setup.snippets { bytes += snippet.logBytes }
        }
        if let words {
            bytes += 8192
            for list in [words.names, words.replacements] {
                for (key, value) in list { bytes += key.utf8.count + value.utf8.count + 16 }
            }
        }
        switch input {
        case .event(.paste(let text)), .action(.character(let text), _), .app(let text?):
            bytes += text.utf8.count
        case .event(.dictated(let text, let plain, _, _)):
            bytes += text.utf8.count + (plain?.utf8.count ?? 0)
        case .event(.swipe(let points)): bytes += points.count * 96
        case .event(.snippet(let snippet)): bytes += snippet.logBytes
        case .event(.quicklink(let link, _)): bytes += link.link.utf8.count + link.name.utf8.count
        case .pick(let word): bytes += word.logBytes
        case .event(.type(let key, let tap)):
            bytes += tap.key.utf8.count
            if case .character(let text) = key.action { bytes += text.utf8.count }
        case .grid: bytes += 8192
        default: break
        }
        return bytes
    }
}

extension Suggestion {
    fileprivate var logBytes: Int {
        var bytes = text.utf8.count + 64
        if case .answer(let replacing) = kind { bytes += replacing.utf8.count }
        return bytes
    }
}

extension Snippet {
    fileprivate var logBytes: Int {
        128 + id.utf8.count + name.utf8.count + text.utf8.count + keyword.utf8.count + tag.utf8.count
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

    var words: SessionLog.Words? { Self.words(corrector, settings: settings) }

    static func words(_ corrector: Corrector?, settings: KeyboardSettings) -> SessionLog.Words? {
        guard let corrector else { return nil }
        return SessionLog.Words(
            lexicon: corrector.lexicon.map {
                SessionLog.Model(
                    size: $0.bytes.count, corpus: settings.letters == .hebrew ? corrector.corpusContext != nil : nil)
            },
            network: corrector.network.map { SessionLog.Model(size: $0.bytes.count, personal: $0.personal) },
            memory: corrector.memory, names: corrector.names, replacements: corrector.replacements,
            app: corrector.app, grid: corrector.grid)
    }

    mutating func begins(_ input: SessionLog.Input) -> Bool {
        guard !traits.isPrivate, log?.isOpen == false, log?.isFull == false else { return false }
        if log?.needsSegment == true {
            let (setup, words) = (setup, words)
            guard log?.advance(setup: setup, words: words) == true else { return false }
        }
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
        guard index >= 0 else { return }
        let index = index - (log?.segment?.offset ?? 0)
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
            log?.isFull == false, log?.needsSegment == false, (log?.rankings?.count ?? 0) < SessionLog.most
        else { return }
        var result = timing.sample
        result.used = used
        result.receivedMS = timing.clock.now
        if log?.rankings == nil { log?.rankings = [] }
        log?.rankings?.append(result)
        log?.chargeRanking()
    }
}

extension SessionLog {
    mutating func chargeRanking() {
        budget?.events -= 256
        if isFull { cut = .eventBudget }
    }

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
        guard isOpen else { return }
        var index = steps.count - 1
        steps[index].stale = bar == nil
        steps[index].corrections = max(0, tally.corrected - seen.corrected)
        steps[index].undos = max(0, tally.undone - seen.undone)
        isOpen = false
        seen.setup = setup
        seen.corrector = corrector.map(ObjectIdentifier.init)
        seen.version = corrector?.version ?? 0
        if let bar, bar != seen.bar || source != seen.source {
            steps[index].barSource = source
            seen.source = source
            steps[index].bar = bar
            seen.bar = bar
        }
        if budget?.accepts(steps[index]) == false {
            let step = steps.removeLast()
            guard save != nil, index > 0, step.estimate <= Budget().events else {
                seen.request = nil
                cut = .eventBudget
                return
            }
            guard advance(setup: setup, words: TypingEngine.words(corrector, settings: setup.settings)) else { return }
            steps.append(step)
            budget?.events -= step.estimate
            index = 0
        }
        if let words = steps[index].words, budget?.keeps(words.memory) == false {
            let prior = steps[..<index].last { $0.words != nil }?.words?.memory
            steps[index].words?.memory = prior ?? TypingMemory()
            omitMemory(at: index)
        }
        if isFull { cut = .eventBudget }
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
