import Foundation
import KeyboardCore
import NivLatinIME

/// The pinned AOSP native engine, with the source's own read-only binary dictionary.
/// The C bridge serializes the native engine's process-wide state across suggestion snapshots.
nonisolated public final class LatinIMESuggestions: HebrewNativeSupplement, @unchecked Sendable {
    private let handle: OpaquePointer

    public init?(dictionary: URL) {
        guard
            let handle = dictionary.withUnsafeFileSystemRepresentation({ path in
                path.flatMap(niv_latinime_open)
            })
        else { return nil }
        self.handle = handle
    }

    deinit { niv_latinime_close(handle) }

    public func probability(of text: String) -> Int? {
        let codes = text.unicodeScalars.map { Int32($0.value) }
        guard !codes.isEmpty, codes.count < Int(NIV_LATINIME_MAX_WORD) else { return nil }
        let probability = codes.withUnsafeBufferPointer {
            niv_latinime_probability(handle, $0.baseAddress, Int32($0.count))
        }
        return probability >= 0 ? Int(probability) : nil
    }

    public func candidates(for word: TypedWord, grid: KeyGrid) -> [HebrewNativeCandidate] {
        let text = CorpusContextIndex.normalized(word.text)
        let codes = text.unicodeScalars.map { Int32($0.value) }
        guard !codes.isEmpty, codes.count < Int(NIV_LATINIME_MAX_WORD),
            codes.allSatisfy({ (0x05D0...0x05EA).contains($0) || [0x05F3, 0x05F4].contains($0) })
        else { return [] }
        let geometry = grid.rows.flatMap { row in
            row.compactMap { item -> (Int32, Rect)? in
                let label = item.key.action == .space ? " " : item.key.text(shifted: false) ?? ""
                guard label.unicodeScalars.count == 1, let scalar = label.unicodeScalars.first,
                    item.frame.x.isFinite, item.frame.y.isFinite, item.frame.width.isFinite, item.frame.height.isFinite,
                    item.frame.width >= 1, item.frame.height >= 1,
                    scalar.value == 32 || (0x05D0...0x05EA).contains(scalar.value)
                        || [0x05F3, 0x05F4].contains(scalar.value)
                else { return nil }
                return (Int32(scalar.value), item.frame)
            }
        }
        guard !geometry.isEmpty, geometry.count <= Int(NIV_LATINIME_MAX_KEYS),
            geometry.contains(where: { (0x05D0...0x05EA).contains($0.0) })
        else { return [] }
        // Translate the actual key frames into one nonnegative coordinate system.
        let ox = geometry.map { $0.1.x }.min() ?? 0
        let oy = geometry.map { $0.1.y }.min() ?? 0
        let width = geometry.map { $0.1.x + $0.1.width - ox }.max() ?? 0
        let height = geometry.map { $0.1.y + $0.1.height - oy }.max() ?? 0
        guard width > 0, height > 0, width < 8191, height < 8191 else { return [] }
        let keys = geometry.map { (code, rect) in
            let x = Int32((rect.x - ox).rounded(.down))
            let y = Int32((rect.y - oy).rounded(.down))
            return NivLatinIMEKey(
                code: code, x: x, y: y,
                width: max(1, Int32((rect.x + rect.width - ox).rounded(.up)) - x),
                height: max(1, Int32((rect.y + rect.height - oy).rounded(.up)) - y))
        }
        let letters = keys.filter { $0.code != 32 }
        guard !letters.isEmpty else { return [] }
        let ws = letters.map(\.width).sorted()
        let hs = letters.map(\.height).sorted()
        // Split keyboards may repeat a key. The native engine stores one frame per code point,
        // so in that layout use exact-code input rather than an incorrect touch position.
        let hasTaps = text == word.text && codes.count == word.taps.count && Set(keys.map(\.code)).count == keys.count
        func coordinate(_ value: Double, origin: Double, bound: Double) -> Int32 {
            let relative = value - origin
            return relative.isFinite && relative >= 0 && relative < bound ? Int32(relative.rounded(.down)) : -1
        }
        let xs: [Int32] = hasTaps ? word.taps.map { coordinate($0.x, origin: ox, bound: width) } : []
        let ys: [Int32] = hasTaps ? word.taps.map { coordinate($0.y, origin: oy, bound: height) } : []
        let previous = (word.previous ?? "").unicodeScalars.map { Int32($0.value) }
        let previousCodes = previous.count < Int(NIV_LATINIME_MAX_WORD) ? previous : []
        var output = [NivLatinIMEResult](repeating: NivLatinIMEResult(), count: Int(NIV_LATINIME_MAX_RESULTS))
        let count = keys.withUnsafeBufferPointer { keys in
            codes.withUnsafeBufferPointer { codes in
                xs.withUnsafeBufferPointer { xs in
                    ys.withUnsafeBufferPointer { ys in
                        previousCodes.withUnsafeBufferPointer { previous in
                            output.withUnsafeMutableBufferPointer { out in
                                niv_latinime_suggest(
                                    handle, keys.baseAddress, Int32(keys.count),
                                    Int32(width.rounded(.up)), Int32(height.rounded(.up)),
                                    ws[ws.count / 2], hs[hs.count / 2],
                                    codes.baseAddress, hasTaps ? xs.baseAddress : nil, hasTaps ? ys.baseAddress : nil,
                                    Int32(codes.count), previous.baseAddress, Int32(previous.count),
                                    out.baseAddress, Int32(out.count))
                            }
                        }
                    }
                }
            }
        }
        guard count > 0, count <= output.count else { return [] }
        var seen = Set<String>()
        return output.prefix(Int(count)).compactMap { row in
            guard row.length > 0, row.length <= NIV_LATINIME_MAX_WORD, row.score > 0,
                row.type & 0x8000_0000 == 0
            else { return nil }
            var storage = row.codepoints
            let value: String? = withUnsafeBytes(of: &storage) { bytes in
                let scalars = bytes.bindMemory(to: Int32.self).prefix(Int(row.length))
                var result = String.UnicodeScalarView()
                for scalar in scalars {
                    guard scalar > 0, let value = Unicode.Scalar(UInt32(scalar)) else { return nil }
                    result.append(value)
                }
                return String(result)
            }
            guard let value, seen.insert(value).inserted else { return nil }
            return HebrewNativeCandidate(text: value, score: Int(row.score), flags: row.type)
        }
    }
}
