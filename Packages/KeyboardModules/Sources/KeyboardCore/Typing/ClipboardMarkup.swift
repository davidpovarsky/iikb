/// Whether the HTML or RTF an app copies beside a text says anything the text alone doesn't. Browsers and mail apps
/// wrap ordinary words in fonts, colors, sizes and direction; those go with a plain paste anyway. Bold, italics, lines
/// through or under words, headings, lists, tables, images and links under other words are formatting worth keeping.
///
/// One bounded pass over the bytes: a keyboard has little memory, and UIKit's own HTML reader needs WebKit and the main
/// thread. Whatever it can't tell is `nil`, which the caller treats as formatted.
public enum ClipboardMarkup {
    public static let maximumBytes = 512 * 1024

    public static func isPlain(html bytes: [UInt8]) -> Bool? {
        guard bytes.count <= maximumBytes, !bytes.prefix(256).contains(0) else { return nil }
        var scan = HTMLScan(bytes)
        return scan.run()
    }

    public static func isPlain(rtf bytes: [UInt8]) -> Bool? {
        guard bytes.count <= maximumBytes, bytes.starts(with: Array("{\\rtf".utf8)) else { return nil }
        var scan = RTFScan(bytes)
        return scan.run()
    }

    /// Letters and marks you see, so an empty `<b></b>` or a bold space is no formatting.
    fileprivate static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0...0x20, 0x7F...0xA0, 0xAD, 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF: false
        default: !scalar.properties.isWhitespace
        }
    }

    /// `nil` when the address leads nowhere: a page's own script or anchor, or what iOS detects in a text by itself.
    fileprivate static func shows(_ address: String, as text: String) -> Bool? {
        let address = visible(address)
        let lower = address.lowercased()
        if lower.isEmpty || ["#", "javascript:", "x-apple-data-detectors:"].contains(where: lower.hasPrefix) {
            return nil
        }
        if lower.hasPrefix("tel:") {
            let digits = { (text: String) in text.filter { $0.isASCII && $0.isNumber } }
            return digits(address) == digits(text) && !text.contains(where: \.isLetter)
        }
        return bare(address) == bare(visible(text))
    }

    private static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter(isVisible)))
    }

    private static func bare(_ address: String) -> String {
        var bytes: [UInt8] = []
        let raw = Array(address.utf8)
        var index = 0
        while index < raw.count {
            if raw[index] == UInt8(ascii: "%"), index + 2 < raw.count, let high = hex(raw[index + 1]),
                let low = hex(raw[index + 2])
            {
                bytes.append(high << 4 | low)
                index += 3
            } else {
                bytes.append(raw[index])
                index += 1
            }
        }
        var text = String(decoding: bytes, as: UTF8.self).lowercased()
        for scheme in ["https://", "http://", "mailto:"] where text.hasPrefix(scheme) {
            text.removeFirst(scheme.count)
        }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        if text.hasSuffix("/") { text.removeLast() }
        return text
    }

    fileprivate static func hex(_ byte: UInt8) -> UInt8? {
        Character(Unicode.Scalar(byte)).hexDigitValue.map(UInt8.init)
    }
}

/// What the words at one place in the markup look like.
private struct MarkupStyle {
    var bold = false
    var italic = false
    var lined = false
    var shifted = false
    var structured = false
    var hidden = false
    /// The list item or table cell the words are in, 0 outside any.
    var block = 0

    var isFormatted: Bool { bold || italic || shifted || structured }
}

/// Where the words were found. One item or one cell alone is how a browser copies a few words from inside a list or a
/// page laid out with a table; a second one, or words beside it, is a list or a table.
private struct MarkupBlocks {
    private var first: Int?

    /// Whether `block` and the ones before it make a list or a table.
    mutating func add(_ block: Int) -> Bool {
        guard let first else {
            self.first = block
            return false
        }
        return first != block
    }
}

private struct HTMLScan {
    private struct Element {
        var name: String
        var style: MarkupStyle
    }

    private struct Link {
        var address: String
        var text = ""
    }

    private static let images: Set = [
        "img", "picture", "svg", "video", "audio", "canvas", "object", "embed", "iframe", "math",
    ]
    private static let empty: Set = [
        "area", "base", "br", "col", "hr", "input", "link", "meta", "param", "source", "track", "wbr",
    ]
    private static let unread: Set = ["style", "script", "title", "template", "textarea"]
    private static let maximumDepth = 512

    private let bytes: [UInt8]
    private var index = 0
    private var stack: [Element] = []
    private var rules: [String: [String]] = [:]
    private var link: Link?
    private var blocks = MarkupBlocks()
    private var blockCount = 0
    private var sawText = false

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func run() -> Bool? {
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "<"), index + 1 < bytes.count {
                let next = bytes[index + 1]
                if next == UInt8(ascii: "!") || next == UInt8(ascii: "?") {
                    skipDeclaration()
                    continue
                }
                if next == UInt8(ascii: "/") {
                    index += 2
                    let name = tagName()
                    skip(past: UInt8(ascii: ">"))
                    guard close(name) else { return false }
                    continue
                }
                if Character(Unicode.Scalar(next)).isLetter, next < 0x80 {
                    index += 1
                    guard open(tagName()) else { return false }
                    if stack.count > Self.maximumDepth { return nil }
                    continue
                }
            }
            guard text() else { return false }
        }
        guard endLink() else { return false }
        return sawText ? true : nil
    }

    private mutating func text() -> Bool {
        let start = index
        index += 1
        while index < bytes.count, bytes[index] != UInt8(ascii: "<") { index += 1 }
        let style = stack.last?.style ?? MarkupStyle()
        guard !style.hidden else { return true }
        let text = Self.decoded(bytes[start..<index])
        if link != nil { link?.text += text }
        guard text.unicodeScalars.contains(where: ClipboardMarkup.isVisible) else { return true }
        sawText = true
        // A link is underlined as a matter of course.
        return !style.isFormatted && !(style.lined && link == nil) && !blocks.add(style.block)
    }

    private mutating func open(_ name: String) -> Bool {
        let attributes = attributes()
        guard !Self.images.contains(name) else { return false }
        if Self.unread.contains(name) {
            let start = index
            let end = Array("</\(name)".utf8)
            while index < bytes.count, !matches(end, at: index) { index += 1 }
            if name == "style" { read(sheet: String(decoding: bytes[start..<index], as: UTF8.self)) }
            return true
        }
        guard !Self.empty.contains(name) else { return true }
        if name == "a" {
            guard endLink() else { return false }
            if let address = attributes["href"] { link = Link(address: address) }
        }
        var style = stack.last?.style ?? MarkupStyle()
        // A child can undo its parent's weight and slant but not a line under it, as in CSS.
        var lined = false
        switch name {
        case "b", "strong", "th": style.bold = true
        case "i", "em", "cite", "var", "dfn", "address": style.italic = true
        case "u", "ins", "s", "strike", "del": lined = true
        case "sup", "sub": style.shifted = true
        case "h1", "h2", "h3", "h4", "h5", "h6", "pre", "code", "kbd", "samp", "mark": style.structured = true
        // Mail wraps the message you copy from in a cited quote.
        case "blockquote" where attributes["type"]?.lowercased() != "cite": style.structured = true
        default: break
        }
        if ["li", "dt", "dd", "td", "th"].contains(name) {
            blockCount += 1
            style.block = blockCount
        }
        if attributes["hidden"] != nil { style.hidden = true }
        let classes = attributes["class"]?.lowercased().split(whereSeparator: \.isWhitespace) ?? []
        for selector in [name] + classes.flatMap({ [".\($0)", "\(name).\($0)"] }) {
            for declarations in rules[selector] ?? [] { apply(declarations, to: &style, lined: &lined) }
        }
        if let own = attributes["style"] { apply(own, to: &style, lined: &lined) }
        style.lined = style.lined || lined
        stack.append(Element(name: name, style: style))
        return true
    }

    private mutating func close(_ name: String) -> Bool {
        guard let last = stack.lastIndex(where: { $0.name == name }) else { return true }
        let endsLink = stack[last...].contains { $0.name == "a" }
        stack.removeSubrange(last...)
        return !endsLink || endLink()
    }

    private mutating func endLink() -> Bool {
        guard let ended = link else { return true }
        link = nil
        guard ended.text.unicodeScalars.contains(where: ClipboardMarkup.isVisible) else { return true }
        return ClipboardMarkup.shows(ended.address, as: ended.text) ?? true
    }

    // MARK: Styles

    /// Rules for a tag, a class or a tag's class, which is how Word and Cocoa write a copied text's own styles.
    private mutating func read(sheet: String) {
        var rest = Substring(sheet)
        while let open = rest.firstIndex(where: { $0 == "{" || $0 == ";" }) {
            guard rest[open] == "{" else {
                rest = rest[rest.index(after: open)...]
                continue
            }
            var depth = 0
            let end = rest[open...].firstIndex {
                depth += $0 == "{" ? 1 : $0 == "}" ? -1 : 0
                return depth == 0
            }
            guard let end else { return }
            var selectors = rest[..<open]
            if let comment = selectors.lastIndex(of: "/") { selectors = selectors[selectors.index(after: comment)...] }
            let body = String(rest[rest.index(after: open)..<end])
            rest = rest[rest.index(after: end)...]
            if selectors.contains("@") { continue }
            for selector in selectors.lowercased().split(separator: ",") {
                var name = selector.drop { $0.isWhitespace || "<!-".contains($0) }
                while name.last?.isWhitespace == true { name.removeLast() }
                guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || ".-_".contains($0) }) else {
                    continue
                }
                rules[String(name), default: []].append(body)
            }
        }
    }

    private func apply(_ declarations: String, to style: inout MarkupStyle, lined: inout Bool) {
        for declaration in declarations.lowercased().split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let property = declaration[..<colon].filter { !$0.isWhitespace }
            let words = declaration[declaration.index(after: colon)...].split {
                $0.isWhitespace || $0 == "!" || $0 == ","
            }
            guard let first = words.first else { continue }
            switch property {
            case "font-weight":
                if let bold = Self.weight(first) { style.bold = bold }
            case "font-style":
                if let italic = Self.slant(first) { style.italic = italic }
            case "font":
                // Everything before the size; the names after it may say Bold themselves.
                let leading = words.prefix { word in
                    !(word.first?.isNumber == true && !word.allSatisfy(\.isNumber)) && word.first != "."
                }
                guard leading.count < words.count else { continue }
                style.bold = leading.contains { Self.weight($0) == true }
                style.italic = leading.contains { Self.slant($0) == true }
            case "text-decoration", "text-decoration-line", "-webkit-text-decoration",
                "-webkit-text-decorations-in-effect":
                if words.contains(where: { ["underline", "line-through", "overline"].contains($0) }) {
                    lined = true
                } else if first == "none" || first == "initial" {
                    lined = false
                }
            case "vertical-align":
                if first == "super" || first == "sub" { style.shifted = true }
                if first == "baseline" { style.shifted = false }
            case "display":
                if first == "none" { style.hidden = true }
            case "mso-list":
                // Word's lists are paragraphs; the bullet itself is a span marked Ignore.
                if first != "ignore", first != "none" { style.structured = true }
            default: break
            }
        }
    }

    private static func weight(_ word: Substring) -> Bool? {
        if let number = Int(word) { return number >= 600 }
        return ["bold": true, "bolder": true, "normal": false, "lighter": false, "initial": false][String(word)]
    }

    private static func slant(_ word: Substring) -> Bool? {
        ["italic": true, "oblique": true, "normal": false, "initial": false][String(word)]
    }

    // MARK: Bytes

    private mutating func tagName() -> String {
        let start = index
        while index < bytes.count, !Self.isSpace(bytes[index]), bytes[index] != UInt8(ascii: ">"),
            bytes[index] != UInt8(ascii: "/")
        { index += 1 }
        return String(decoding: bytes[start..<index], as: UTF8.self).lowercased()
    }

    /// The tag's attributes, leaving `index` after its `>`.
    private mutating func attributes() -> [String: String] {
        var found: [String: String] = [:]
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: ">") {
                index += 1
                return found
            }
            if Self.isSpace(byte) || byte == UInt8(ascii: "/") {
                index += 1
                continue
            }
            let start = index
            index += 1
            while index < bytes.count, !Self.isSpace(bytes[index]), !"=>/".utf8.contains(bytes[index]) { index += 1 }
            let name = String(decoding: bytes[start..<index], as: UTF8.self).lowercased()
            skipSpaces()
            var value = bytes[index..<index]
            if index < bytes.count, bytes[index] == UInt8(ascii: "=") {
                index += 1
                skipSpaces()
                if index < bytes.count, bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'") {
                    let quote = bytes[index]
                    index += 1
                    let start = index
                    while index < bytes.count, bytes[index] != quote { index += 1 }
                    value = bytes[start..<index]
                    if index < bytes.count { index += 1 }
                } else {
                    let start = index
                    while index < bytes.count, !Self.isSpace(bytes[index]), bytes[index] != UInt8(ascii: ">") {
                        index += 1
                    }
                    value = bytes[start..<index]
                }
            }
            if ["style", "class", "href", "type", "hidden"].contains(name), found[name] == nil {
                found[name] = Self.decoded(value)
            }
        }
        return found
    }

    private mutating func skipDeclaration() {
        if matches(Array("<!--".utf8), at: index) {
            index += 4
            let end = Array("-->".utf8)
            while index < bytes.count, !matches(end, at: index) { index += 1 }
        }
        skip(past: UInt8(ascii: ">"))
    }

    private mutating func skip(past byte: UInt8) {
        while index < bytes.count, bytes[index] != byte { index += 1 }
        if index < bytes.count { index += 1 }
    }

    private mutating func skipSpaces() {
        while index < bytes.count, Self.isSpace(bytes[index]) { index += 1 }
    }

    /// `text` is lowercase.
    private func matches(_ text: [UInt8], at start: Int) -> Bool {
        guard start + text.count <= bytes.count else { return false }
        for offset in text.indices {
            let byte = bytes[start + offset]
            guard (0x41...0x5A ~= byte ? byte | 0x20 : byte) == text[offset] else { return false }
        }
        return true
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || 0x09...0x0D ~= byte }

    /// Only the entities that change what's read here: spaces, marks of direction, and those an address or a style needs.
    private static func decoded(_ bytes: ArraySlice<UInt8>) -> String {
        let text = String(decoding: bytes, as: UTF8.self)
        guard bytes.contains(UInt8(ascii: "&")) else { return text }
        var result = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";"),
                let scalar = entity(rest[rest.index(after: start)..<end])
            else {
                result.append("&")
                rest.removeFirst()
                continue
            }
            result.unicodeScalars.append(scalar)
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }

    private static func entity(_ name: Substring) -> Unicode.Scalar? {
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init)
        }
        if name.hasPrefix("#") { return UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init) }
        let named: [Substring: Unicode.Scalar] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ensp": "\u{2002}",
            "emsp": "\u{2003}", "thinsp": "\u{2009}", "zwnj": "\u{200C}", "zwj": "\u{200D}", "lrm": "\u{200E}",
            "rlm": "\u{200F}", "shy": "\u{AD}",
        ]
        return named[name]
    }
}

private struct RTFScan {
    private enum Destination {
        case text, address, shown
    }

    private struct Group {
        var style = MarkupStyle()
        /// Word marks right-to-left words bold and italic by names of their own.
        var otherBold = false
        var otherItalic = false
        var inList = false
        var inTable = false
        var destination = Destination.text
        var skipped = false
        /// How many characters stand in for each `\u` for readers that don't know it.
        var fallback = 1
        /// The group that holds a link's words, whose end is the link's.
        var endsLink = false
    }

    /// Tables of fonts, colors and styles, and parts of a document that aren't its text.
    private static let unread: Set = [
        "fonttbl", "colortbl", "stylesheet", "info", "header", "headerl", "headerr", "headerf", "footer", "footerl",
        "footerr", "footerf", "listtext", "xe", "tc", "filetbl", "revtbl",
    ]
    private static let images: Set = [
        "pict", "shppict", "nonshppict", "object", "shp", "shpinst", "NeXTGraphic",
    ]
    private static let marks: Set = [
        "bullet", "emdash", "endash", "lquote", "rquote", "ldblquote", "rdblquote",
    ]
    private static let maximumDepth = 512

    private let bytes: [UInt8]
    private var index = 0
    private var group = Group()
    private var outer: [Group] = []
    private var address: String?
    private var shown = ""
    private var linedLink = false
    private var blocks = MarkupBlocks()
    private var blockCount = 1
    private var skipping = 0
    private var sawText = false

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func run() -> Bool? {
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            switch byte {
            case UInt8(ascii: "{"):
                skipping = 0
                outer.append(group)
                group.endsLink = false
                if outer.count > Self.maximumDepth { return nil }
            case UInt8(ascii: "}"):
                skipping = 0
                if group.endsLink, !endLink() { return false }
                guard let last = outer.popLast() else { return sawText ? true : nil }
                group = last
            case UInt8(ascii: "\\"):
                guard control() else { return false }
            case 0x0A, 0x0D: continue
            default:
                guard text(Unicode.Scalar(byte)) else { return false }
            }
        }
        return sawText ? true : nil
    }

    private mutating func text(_ scalar: Unicode.Scalar) -> Bool {
        if skipping > 0 {
            skipping -= 1
            return true
        }
        guard !group.skipped else { return true }
        if group.destination == .address {
            address = (address ?? "") + String(scalar)
            return true
        }
        guard !group.style.hidden else { return true }
        if group.destination == .shown { shown.unicodeScalars.append(scalar) }
        guard ClipboardMarkup.isVisible(scalar) else { return true }
        sawText = true
        let inLink = group.destination == .shown
        if group.style.lined, inLink { linedLink = true }
        return !group.style.isFormatted && !group.otherBold && !group.otherItalic && !(group.style.lined && !inLink)
            && !blocks.add(group.inList || group.inTable ? blockCount : 0)
    }

    private mutating func endLink() -> Bool {
        defer {
            address = nil
            shown = ""
            linedLink = false
        }
        guard shown.unicodeScalars.contains(where: ClipboardMarkup.isVisible) else { return true }
        let words = (address ?? "").split(whereSeparator: \.isWhitespace)
        guard words.first?.uppercased() == "HYPERLINK", words.count > 1, !words[1].hasPrefix("\\") else {
            return !linedLink
        }
        return ClipboardMarkup.shows(words[1].filter { $0 != "\"" }, as: shown) ?? true
    }

    private mutating func control() -> Bool {
        guard index < bytes.count else { return true }
        let byte = bytes[index]
        guard (byte | 0x20) >= 0x61, (byte | 0x20) <= 0x7A else {
            index += 1
            switch byte {
            case UInt8(ascii: "'"):
                guard index + 1 < bytes.count, let high = ClipboardMarkup.hex(bytes[index]),
                    let low = ClipboardMarkup.hex(bytes[index + 1])
                else { return true }
                index += 2
                return text(Self.scalar(high << 4 | low))
            case UInt8(ascii: "*"):
                // What follows is for readers that know it: a link's address or an image here, and nothing else.
                guard index + 1 < bytes.count, bytes[index] == UInt8(ascii: "\\") else { return true }
                index += 1
                let (name, _) = word()
                if Self.images.contains(name), !group.skipped { return false }
                if name == "fldinst" { group.destination = .address } else { group.skipped = true }
                return true
            case UInt8(ascii: "\\"), UInt8(ascii: "{"), UInt8(ascii: "}"): return text(Unicode.Scalar(byte))
            case UInt8(ascii: "~"): return text("\u{A0}")
            case UInt8(ascii: "_"): return text("-")
            case 0x0A, 0x0D: blockCount += 1
            default: break
            }
            return true
        }
        let (name, value) = word()
        let isOn = value != 0
        switch name {
        case "u":
            guard let value else { return true }
            let kept = text(Unicode.Scalar(UInt32(truncatingIfNeeded: value) & 0xFFFF) ?? "\u{FFFD}")
            skipping = group.fallback
            return kept
        case "uc": group.fallback = min(max(value ?? 1, 0), 16)
        case "bin": index = min(bytes.count, index + min(max(value ?? 0, 0), bytes.count))
        case "b": group.style.bold = isOn
        case "i": group.style.italic = isOn
        case "ab": group.otherBold = isOn
        case "ai": group.otherItalic = isOn
        case "strike", "striked": group.style.lined = isOn
        case "ulnone": group.style.lined = false
        case "ulc": break
        case "super", "sub": group.style.shifted = isOn
        case "nosupersub": group.style.shifted = false
        case "up", "dn": group.style.shifted = isOn
        case "v": group.style.hidden = isOn
        case "plain":
            group.style = MarkupStyle()
            group.otherBold = false
            group.otherItalic = false
        case "pard":
            group.inList = false
            group.inTable = false
        case "ls": group.inList = isOn
        case "pntext":
            group.skipped = true
            if !outer.isEmpty { outer[outer.count - 1].inList = true }
        case "intbl": group.inTable = true
        case "par", "cell", "nestcell", "row", "nestrow": blockCount += 1
        case "fldinst": group.destination = .address
        case "fldrslt":
            group.destination = .shown
            group.endsLink = true
        default:
            if name.hasPrefix("ul") { group.style.lined = isOn }
            if Self.unread.contains(name) { group.skipped = true }
            if Self.images.contains(name), !group.skipped { return false }
            if Self.marks.contains(name) { return text("\u{2022}") }
        }
        return true
    }

    /// A control word and its number, leaving `index` after the space that ends them.
    private mutating func word() -> (name: String, value: Int?) {
        let start = index
        while index < bytes.count, 0x61...0x7A ~= bytes[index] | 0x20 { index += 1 }
        let name = String(decoding: bytes[start..<index], as: UTF8.self)
        let number = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
        while index < bytes.count, 0x30...0x39 ~= bytes[index] { index += 1 }
        let value = Int(String(decoding: bytes[number..<index], as: UTF8.self))
        if index < bytes.count, bytes[index] == 0x20 { index += 1 }
        return (name, value)
    }

    /// Only whether it shows matters, and every code page keeps its one space at A0.
    private static func scalar(_ byte: UInt8) -> Unicode.Scalar { Unicode.Scalar(byte) }
}
