public struct SessionArchive {
    public typealias Object = [String: Any]
    public static let version = 1
    public enum Failure: Error { case invalidLog, missingBase, unknownVersion, unknownSession }

    private var memory: Object?

    public init() {}

    public mutating func append(
        _ session: Object, null: Any, equal: (Any, Any) -> Bool
    ) throws -> Object {
        var hasBase = false
        let result = try Self.transform(session) { words in
            if let next = words["memory"] as? Object {
                if let memory {
                    words["memory"] = nil
                    words["memoryDelta"] = Self.difference(memory, next, null: null, equal: equal)
                }
                memory = next
                hasBase = true
            } else {
                guard hasBase else { throw Failure.missingBase }
                try apply(words, null: null, equal: equal)
            }
        }
        return result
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
        return try transform(sessions[session - 1]) { words in
            try reader.apply(words, null: null, equal: equal)
            words["memory"] = reader.memory
            words["memoryDelta"] = nil
        }
    }

    private static func transform(_ session: Object, visit: (inout Object) throws -> Void) throws -> Object {
        guard var steps = session["steps"] as? [Object], session["build"] is String else { throw Failure.invalidLog }
        var result = session
        for index in steps.indices {
            if var words = steps[index]["words"] as? Object {
                try visit(&words)
                steps[index]["words"] = words
            }
        }
        result["steps"] = steps
        return result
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

    private static func difference(_ old: Object, _ new: Object, null: Any, equal: (Any, Any) -> Bool) -> Object {
        var result = Object()
        for key in old.keys where new[key] == nil { result[key] = null }
        for (key, value) in new {
            guard let previous = old[key] else {
                result[key] = value
                continue
            }
            if let left = previous as? Object, let right = value as? Object {
                let patch = difference(left, right, null: null, equal: equal)
                if !patch.isEmpty { result[key] = patch }
            } else if !equal(previous, value) {
                if key == "kept", let left = previous as? [String], let right = value as? [String],
                    Set(left) == Set(right)
                {
                    continue
                }
                result[key] = value
            }
        }
        return result
    }
}
