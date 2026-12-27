final class MemoryDelta: Sendable {
    let previous: TypingMemory
    let current: TypingMemory

    init(previous: TypingMemory, current: TypingMemory) {
        self.previous = previous
        self.current = current
    }

    private enum Key: CodingKey { case memoryDelta, memory }
    struct DifferentSpelling: Error {}

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        do {
            try container.encode(fields(previous, current), forKey: .memoryDelta)
        } catch is DifferentSpelling {
            try container.encode(current, forKey: .memory)
        }
    }

    static func estimate(_ value: any Encodable) -> Int {
        let fields = Fields()
        guard (try? value.encode(to: fields)) != nil else { return Int.max / 2 }
        var bytes = 256
        for field in fields.values.values {
            switch field {
            case let words as Set<String>:
                for word in words { bytes += word.utf8.count + 4 }
            case let counts as [String: Int]:
                bytes += size(counts)
            case let following as [String: [String: Int]]:
                for (key, counts) in following { bytes += key.utf8.count + 6 + size(counts) }
            case let apps as [String: AppWords]:
                for (key, app) in apps { bytes += key.utf8.count + estimate(app) }
            case let domains as [String: TypingMemory]:
                for (key, domain) in domains { bytes += key.utf8.count + estimate(domain) }
            case let touches as TouchModel:
                bytes += estimate(touches)
            case let layouts as [String: [String: KeyTouches]]:
                for layout in layouts.values { bytes += layout.count * 1024 }
            case let recent as [String: [String: [Offset]]]:
                for layout in recent.values {
                    for offsets in layout.values { bytes += 16 + offsets.count * 64 }
                }
            default: break
            }
        }
        return bytes
    }

    private static func size(_ counts: [String: Int]) -> Int {
        counts.reduce(0) { $0 + $1.key.utf8.count + (0...9 ~= $1.value ? 5 : 6) }
    }

    private func fields<T: Encodable>(_ old: T, _ new: T) throws -> [String: Change] {
        let before = Fields()
        let after = Fields()
        try old.encode(to: before)
        try new.encode(to: after)
        var patch = [String: Change]()
        for key in before.values.keys where after.values[key] == nil { patch[key] = .remove }
        for (key, value) in after.values {
            let prior = before.values[key]
            switch (prior, value) {
            case (let a as Int, let b as Int) where a == b: continue
            case (let a as Set<String>, let b as Set<String>)
            where a.count == b.count
                && b.allSatisfy({ word in
                    a.firstIndex(of: word).map { a[$0].utf8.elementsEqual(word.utf8) } == true
                }):
                continue
            case (let a as TouchModel, let b as TouchModel):
                patch[key] = try .nested(fields(a, b))
            case (let a as [String: Int], let b as [String: Int]):
                patch[key] = try changes(a, b)
            case (let a as [String: [String: Int]], let b as [String: [String: Int]]):
                patch[key] = try changes(a, b) { try self.changes($0, $1) }
            case (let a as [String: AppWords], let b as [String: AppWords]):
                patch[key] = try changes(a, b) { try .nested(self.fields($0, $1)) }
            case (let a as [String: TypingMemory], let b as [String: TypingMemory]):
                patch[key] = try changes(a, b) { try .nested(self.fields($0, $1)) }
            case (let a as [String: [String: KeyTouches]], let b as [String: [String: KeyTouches]]):
                patch[key] = try changes(a, b) { try self.changes($0, $1) }
            case (let a as [String: [String: [Offset]]], let b as [String: [String: [Offset]]]):
                patch[key] = try changes(a, b) { try self.changes($0, $1) }
            default: patch[key] = .set(value)
            }
        }
        return patch
    }

    private func changes<T: Encodable & Equatable>(
        _ old: [String: T], _ new: [String: T],
        difference: ((T, T) throws -> Change?)? = nil
    ) throws -> Change? {
        var patch = [String: Change]()
        for (key, value) in new {
            if let index = old.index(forKey: key) {
                let prior = old[index]
                guard prior.key.utf8.elementsEqual(key.utf8) else { throw DifferentSpelling() }
                if let difference {
                    patch[key] = try difference(prior.value, value)
                } else if prior.value != value {
                    patch[key] = .set(value)
                }
            } else {
                patch[key] = .set(value)
            }
        }
        if old.count + patch.count > new.count {
            for key in old.keys where new[key] == nil { patch[key] = .remove }
        }
        return .nested(patch)
    }

    private enum Change: Encodable {
        case remove
        case set(any Encodable)

        static func nested(_ patch: [String: Change]) -> Self? { patch.isEmpty ? nil : .set(patch) }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .remove: try container.encodeNil()
            case .set(let value): try container.encode(value)
            }
        }
    }

    private final class Fields: Encoder {
        var values = [String: any Encodable]()
        var codingPath: [any CodingKey] { [] }
        var userInfo: [CodingUserInfoKey: Any] { [:] }

        func container<Key: CodingKey>(keyedBy: Key.Type) -> KeyedEncodingContainer<Key> {
            KeyedEncodingContainer(Collector<Key>(fields: self))
        }

        func unkeyedContainer() -> any UnkeyedEncodingContainer { preconditionFailure() }
        func singleValueContainer() -> any SingleValueEncodingContainer { preconditionFailure() }

        struct Collector<Key: CodingKey>: KeyedEncodingContainerProtocol {
            let fields: Fields
            var codingPath: [any CodingKey] { [] }
            mutating func encode<T: Encodable>(_ value: T, forKey key: Key) { fields.values[key.stringValue] = value }
            mutating func encodeNil(forKey key: Key) {}
            mutating func nestedContainer<NestedKey: CodingKey>(
                keyedBy: NestedKey.Type, forKey key: Key
            ) -> KeyedEncodingContainer<NestedKey> { preconditionFailure() }
            mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
                preconditionFailure()
            }
            mutating func superEncoder() -> any Encoder { preconditionFailure() }
            mutating func superEncoder(forKey key: Key) -> any Encoder { preconditionFailure() }
        }
    }
}
