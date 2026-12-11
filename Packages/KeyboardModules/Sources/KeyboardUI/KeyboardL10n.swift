import Foundation

public enum KeyboardL10n {
    public static func countLabel(_ formatted: String) -> String {
        let parts = formatted.split(separator: " ", maxSplits: 1)
        guard parts.count == 2 else { return formatted }
        return String(parts[0]) + " " + text(String(parts[1]))
    }

    public static func ageLabel(_ formatted: String) -> String {
        if formatted == "now" { return text("now") }
        guard let unit = formatted.last, ["m", "h", "d", "w", "y"].contains(String(unit)) else { return formatted }
        let key = "age." + String(unit)
        let value = text(key)
        return value == key ? formatted : String(formatted.dropLast()) + value
    }

    public static func text(_ key: String) -> String {
        NSLocalizedString(key, bundle: .module, comment: "")
    }
}
