final class MemoryDelta: Encodable, Sendable {
    let previous: TypingMemory
    let current: TypingMemory

    init(previous: TypingMemory, current: TypingMemory) {
        self.previous = previous
        self.current = current
    }

    func encode(to encoder: any Encoder) throws {
        try fields(previous, current).encode(to: encoder)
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
            case (let a as Set<String>, let b as Set<String>) where a == b: continue
            case (let a as TouchModel, let b as TouchModel):
                patch[key] = try .nested(fields(a, b))
            case (let a as [String: Int], let b as [String: Int]):
                patch[key] = try changes(a, b)
            case (let a as [String: [String: Int]], let b as [String: [String: Int]]):
                patch[key] = try changes(a, b) { try changes($0, $1) }
            case (let a as [String: AppWords], let b as [String: AppWords]):
                patch[key] = try changes(a, b) { try .nested(fields($0, $1)) }
            case (let a as [String: TypingMemory], let b as [String: TypingMemory]):
                patch[key] = try changes(a, b) { try .nested(fields($0, $1)) }
            case (let a as [String: [String: KeyTouches]], let b as [String: [String: KeyTouches]]):
                patch[key] = try changes(a, b) { try changes($0, $1) }
            case (let a as [String: [String: [Offset]]], let b as [String: [String: [Offset]]]):
                patch[key] = try changes(a, b) { try changes($0, $1) }
            default: patch[key] = .set(value)
            }
        }
        return patch
    }

    private func changes<T: Encodable & Equatable>(
        _ old: [String: T], _ new: [String: T],
        difference: (T, T) throws -> Change? = { _, value in .set(value) }
    ) throws -> Change? {
        if old == new { return nil }
        var patch = [String: Change]()
        for (key, value) in new {
            if let prior = old[key] {
                if prior != value { patch[key] = try difference(prior, value) }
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
