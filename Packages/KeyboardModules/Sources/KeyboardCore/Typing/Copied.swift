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

    public init(text: String?, kind: Kind = .text) {
        self.text = text
        self.kind = kind
    }
}

extension TypingEngine {
    public var pasteOffer: Copied? {
        guard let copied, !traits.isPrivate, panel == nil, fill == nil, text.isKnown, text.isEmpty else { return nil }
        return copied
    }
}
