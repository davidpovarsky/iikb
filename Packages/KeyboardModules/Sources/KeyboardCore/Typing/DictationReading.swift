/// How a dictation is read for the field it goes into, which tells the keyboard what it holds: an email or web address
/// keyboard, or a content type of username, email or URL, reads what was said as an address; a number, phone or decimal
/// pad, or a telephone, one-time code, postal code or card number, as its digits, which the field formats itself; a
/// search field as an address when all of what was said is one, and otherwise, like every other field, as prose, which
/// is the speech model's own writing in the person's style. Dictating right after part of an address, with no space
/// between ("john@"), goes on with it. Readings take what the model wrote, not what the style and lists made of it, in
/// the words of the language it was said in.
enum DictationReading {
    /// What a dictation types as the field reads it, or nil when it's prose.
    static func typed(_ said: String, in traits: InputTraits, after before: String, spoken: SpokenForms) -> String? {
        let reading: String? =
            switch (traits.content, traits.kind) {
            case (.url, _), (.other, .url):
                isLiteralURL(said) ? said : SpokenAddress.read(said, spoken)
            case (.emailAddress, _), (.username, _), (.other, .email):
                SpokenAddress.read(said, spoken)
            case (.telephoneNumber, _), (.oneTimeCode, _), (.postalCode, _), (.creditCardNumber, _), (.other, .number):
                SpokenAddress.digits(said, spoken)
            case (.other, .decimal): SpokenAddress.digits(said, point: true, spoken)
            case (.other, .webSearch): SpokenAddress.domain(said, spoken)
            default: nil
            }
        return reading ?? (continuesAddress(before) ? SpokenAddress.read(said, spoken) : nil)
    }

    private static func isLiteralURL(_ text: String) -> Bool {
        guard let match = text.wholeMatch(of: #/(?i:https?)://([^/:?#]+)(?::([0-9]+))?([/?#].*)?/#) else {
            return false
        }
        if let port = match.2, UInt16(port) == nil { return false }
        let host = match.1
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253,
            labels.allSatisfy({ label in
                (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
            })
        else { return false }
        if labels.allSatisfy({ $0.allSatisfy(\.isNumber) }),
            labels.count != 4 || labels.contains(where: { UInt8($0) == nil })
        {
            return false
        }
        guard let suffix = match.3 else { return true }
        let parts = suffix.split(separator: "#", omittingEmptySubsequences: false)
        return parts.count <= 2
            && parts.allSatisfy {
                $0.wholeMatch(of: #/(?:[\p{L}\p{M}\p{N}._~!$&'()*+,;=:@/?-]|%[0-9a-fA-F]{2})*/#) != nil
            }
    }

    /// Whether the text ends in part of an address, which no space separates from the caret.
    private static func continuesAddress(_ before: String) -> Bool {
        let last = before.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).last ?? ""
        return last.contains("@") || last.contains("://") || last.hasPrefix("www.")
    }
}
