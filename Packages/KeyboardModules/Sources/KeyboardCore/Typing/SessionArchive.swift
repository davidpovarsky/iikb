public struct SessionArchive {
    public typealias Object = [String: Any]
    public static let version = 1
    public enum Failure: Error { case invalidLog, missingBase, unknownVersion, unknownSession }

    private var memory: Object?

    public init() {}

    public struct Run {
        public private(set) var header: Object
        public var count = 0
        private var number: Int?

        public init(_ header: Object) {
            self.header = header
            number = (header["segment"] as? Object)?["number"] as? Int
        }

        public mutating func extend(_ next: Object) -> Bool {
            guard let number, number >= 0, number < Int.max, header["cut"] == nil,
                let first = header["segment"] as? Object, let part = next["segment"] as? Object,
                let id = first["recording"] as? String, part["recording"] as? String == id,
                part["number"] as? Int == number + 1, let start = first["offset"] as? Int,
                start >= 0, start <= Int.max - count, part["offset"] as? Int == start + count
            else { return false }
            let omitted = next["omittedMemorySteps"] as? [Int] ?? []
            guard omitted.allSatisfy({ (0..<SessionLog.most).contains($0) }) else { return false }
            if var jobs = next["rankings"] as? [Object] {
                for index in jobs.indices {
                    if let step = jobs[index]["step"] as? Int {
                        guard (0..<SessionLog.most).contains(step) else { return false }
                        jobs[index]["step"] = step + count
                    }
                }
                header["rankings"] = (header["rankings"] as? [Object] ?? []) + jobs
            }
            self.number = number + 1
            if !omitted.isEmpty {
                header["omittedMemorySteps"] =
                    (header["omittedMemorySteps"] as? [Int] ?? []) + omitted.map { count + $0 }
            }
            if let time = next["checkerPreparationMS"] { header["checkerPreparationMS"] = time }
            header["cut"] = next["cut"]
            return true
        }
    }

    public mutating func append(
        _ session: Object, null: Any, equal: (Any, Any) -> Bool
    ) throws -> Object {
        guard let steps = session["steps"] as? [Object], session["build"] is String else { throw Failure.invalidLog }
        var result = session
        var hasBase = false
        result["steps"] = try appendSteps(steps, hasBase: &hasBase, null: null, equal: equal)
        return result
    }

    public mutating func appendSteps(
        _ steps: [Object], hasBase: inout Bool, null: Any, equal: (Any, Any) -> Bool
    ) throws -> [Object] {
        try Self.transform(steps) { words in
            if let next = words["memory"] as? Object {
                if let memory {
                    do {
                        words["memoryDelta"] = try Self.difference(memory, next, null: null, equal: equal)
                        words["memory"] = nil
                    } catch is MemoryDelta.DifferentSpelling {
                        words["memoryDelta"] = nil
                    }
                }
                memory = next
                hasBase = true
            } else {
                guard hasBase else { throw Failure.missingBase }
                try apply(words, null: null, equal: equal)
            }
        }
    }

    public static func select(
        _ file: Object, session: Int, null: Any, equal: (Any, Any) -> Bool
    ) throws -> Object {
        let sessions: [Object]
        if let list = file["sessions"] as? [Object] {
            guard file["version"] as? Int == version else { throw Failure.unknownVersion }
            sessions = list
        } else {
            sessions = [file]
        }
        guard session > 0, session <= sessions.count else { throw Failure.unknownSession }
        var reader = SessionArchive()
        for prior in sessions.prefix(session - 1) {
            guard let steps = prior["steps"] as? [Object] else { throw Failure.invalidLog }
            for step in steps {
                if let words = step["words"] as? Object { try reader.apply(words, null: null, equal: equal) }
            }
        }
        var result = sessions[session - 1]
        guard let steps = result["steps"] as? [Object], result["build"] is String else { throw Failure.invalidLog }
        result["steps"] = try transform(steps) { words in
            try reader.apply(words, null: null, equal: equal)
            words["memory"] = reader.memory
            words["memoryDelta"] = nil
        }
        return result
    }

    public static func stepRanges(_ bytes: UnsafeRawBufferPointer, batchBytes: Int = 256 << 10) throws -> [Range<Int>] {
        var depth = 0
        var position = 0
        var start: Int?
        var ranges = [Range<Int>]()
        func skipSpace() {
            while position < bytes.count && [9, 10, 13, 32].contains(bytes[position]) { position += 1 }
        }
        while position < bytes.count {
            let index = position
            let byte = bytes[index]
            position += 1
            switch byte {
            case 34:
                while position < bytes.count {
                    let next = bytes[position]
                    position += 1
                    if next == 34 { break }
                    if next == 92 { position += 1 }
                }
                if depth == 1, position <= bytes.count, bytes[index..<position].elementsEqual(#""steps""#.utf8) {
                    skipSpace()
                    guard position < bytes.count, bytes[position] == 58 else { continue }
                    position += 1
                    skipSpace()
                    guard position < bytes.count, bytes[position] == 91 else { throw Failure.invalidLog }
                    start = position + 1
                }
            case 123, 91: depth += 1
            case 125, 93:
                if byte == 93, depth == 2, let start {
                    ranges.append(start..<index)
                    return ranges
                }
                depth -= 1
            case 44:
                if depth == 2, let first = start, index - first >= batchBytes {
                    ranges.append(first..<index)
                    start = position
                }
            default: break
            }
        }
        throw Failure.invalidLog
    }

    private static func transform(_ input: [Object], visit: (inout Object) throws -> Void) throws -> [Object] {
        var steps = input
        for index in steps.indices {
            if var words = steps[index]["words"] as? Object {
                try visit(&words)
                steps[index]["words"] = words
            }
        }
        return steps
    }

    private mutating func apply(_ words: Object, null: Any, equal: (Any, Any) -> Bool) throws {
        if let base = words["memory"] as? Object {
            memory = base
        } else if let delta = words["memoryDelta"] as? Object, memory != nil {
            Self.update(&memory!, delta, null: null, equal: equal)
        } else {
            throw Failure.missingBase
        }
    }

    private static func update(_ value: inout Object, _ patch: Object, null: Any, equal: (Any, Any) -> Bool) {
        for (key, item) in patch {
            if let changes = item as? Object {
                var child = value.removeValue(forKey: key) as? Object ?? [:]
                update(&child, changes, null: null, equal: equal)
                value[key] = child
            } else {
                value[key] = equal(item, null) ? nil : item
            }
        }
    }

    private static func difference(_ old: Object, _ new: Object, null: Any, equal: (Any, Any) -> Bool) throws -> Object
    {
        var result = Object()
        for key in old.keys where new[key] == nil { result[key] = null }
        for (key, value) in new {
            guard let index = old.index(forKey: key) else {
                result[key] = value
                continue
            }
            guard old[index].key.utf8.elementsEqual(key.utf8) else { throw MemoryDelta.DifferentSpelling() }
            let previous = old[index].value
            if let left = previous as? Object, let right = value as? Object {
                let patch = try difference(left, right, null: null, equal: equal)
                if !patch.isEmpty { result[key] = patch }
            } else if key == "kept", let left = previous as? [String], let right = value as? [String] {
                if Set(left.map { Array($0.utf8) }) != Set(right.map { Array($0.utf8) }) { result[key] = value }
            } else if !equal(previous, value) {
                result[key] = value
            }
        }
        return result
    }
}
