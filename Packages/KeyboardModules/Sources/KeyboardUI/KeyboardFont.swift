import CoreText
import KeyboardCore
import UIKit

enum KeyboardFont {
    /// SF Compact has no Hebrew, and CoreText fills in Arial Hebrew, whose letters are smaller and shaped unlike the SF Hebrew on
    /// Apple's keys, which the system font brings.
    static func letter(_ size: CGFloat, for text: String) -> UIFont {
        KeyboardMetrics.isHebrew(text) ? .systemFont(ofSize: size) : letter(size)
    }

    static func letter(_ size: CGFloat) -> UIFont {
        guard let compact else { return .systemFont(ofSize: size) }
        return CTFontCreateWithFontDescriptor(compact, size, nil) as UIFont
    }

    // The system keyboard draws keycaps in SF Compact, a system font UIKit doesn't expose by name.
    private static let compact: CTFontDescriptor? = {
        let root = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        let url = URL(fileURLWithPath: root + "/System/Library/Fonts/Core/SFCompact.ttf") as CFURL
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor]
        return descriptors?.first {
            CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String == ".SFCompact-Regular"
        }
    }()
}
