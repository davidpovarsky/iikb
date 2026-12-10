public struct Copied: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text, link, formattedText, image, file, other

        public var requiresSystemPaste: Bool {
            switch self {
            case .text, .link: false
            case .formattedText, .image, .file, .other: true
            }
        }
    }

    public var text: String?
    public var kind: Kind
    public var hasTextFallback: Bool

    public init(text: String?, kind: Kind = .text, hasTextFallback: Bool? = nil) {
        self.text = text
        self.kind = kind
        self.hasTextFallback = hasTextFallback ?? !kind.requiresSystemPaste
    }
}

extension TypingEngine {
    public var pasteOffer: Copied? {
        guard let copied, !traits.isPrivate, panel == nil, fill == nil, text.isKnown, text.isEmpty else { return nil }
        return copied
    }
}
