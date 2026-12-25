import Testing
import UIKit

@testable import KeyboardCore
@testable import KeyboardUI

/// Our Hebrew keys' ink against Apple's own, read off its keyboard's screenshots in the iOS 27.2 simulator, light and dark
/// alike. Arial Hebrew, which SF Compact falls back to, is up to 2pt off these.
@MainActor
struct HebrewAppleTypeTests {
    /// Each letter's width and height, and its foot below the baseline, on an upright iPhone.
    private static let apple: [(String, Double, Double, Double)] = [
        ("א", 11.71, 12.99, 0), ("ב", 11.18, 12.99, 0), ("ג", 7.27, 12.99, 0), ("ד", 11.23, 12.99, 0),
        ("ה", 10.89, 12.99, 0), ("ו", 2.02, 12.99, 0), ("ז", 7.04, 12.99, 0), ("ח", 11.10, 12.99, 0),
        ("ט", 12.18, 13.25, 0.18), ("י", 2.02, 6.16, -6.83), ("ך", 9.33, 16.96, 3.97), ("כ", 9.54, 12.99, 0),
        ("ל", 9.67, 17.29, 0), ("ם", 11.52, 12.99, 0), ("מ", 12.52, 13.06, 0), ("ן", 2.02, 16.96, 3.97),
        ("נ", 5.67, 12.99, 0), ("ס", 12.15, 13.20, 0.21), ("ע", 11.06, 12.99, 0), ("ף", 11.34, 16.96, 3.97),
        ("פ", 11.08, 12.99, 0), ("ץ", 11.03, 16.96, 3.97), ("צ", 10.72, 12.99, 0), ("ק", 11.00, 16.96, 3.97),
        ("ר", 9.44, 12.99, 0), ("ש", 13.83, 13.08, 0.09), ("ת", 13.42, 13.04, 0.05),
    ]

    /// `letter` on `context`'s key: its ink in the key's points.
    private func ink(
        _ letter: String, _ context: LayoutContext, _ screen: Size, key: CGSize, dark: Bool = false
    ) throws -> CGRect {
        var context = context
        context.letters = .hebrew
        context.languages = [.hebrew, .english]
        let metrics = KeyboardMetrics.for(context, screen: screen, window: screen.width, style: .ios27)
        let hinted = context.device == .pad || context.device == .compactPad
        let view = KeyView(key: .character(letter, secondary: hinted ? "3" : nil))
        view.frame = CGRect(origin: .zero, size: key)
        view.theme = .named(.apple, appearance: .automatic, dark: dark, style: .ios27)
        view.configure(KeyFace(content: .letter(letter), secondary: hinted ? "3" : nil), metrics: metrics)
        view.layoutIfNeeded()
        let label = try #require(view.subviews.compactMap { $0 as? UILabel }.first { $0.text == letter })
        let scale = 8.0
        let (width, height) = (Int(key.width * scale), Int(key.height * scale))
        var alpha = [UInt8](repeating: 0, count: width * height)
        try alpha.withUnsafeMutableBytes { bytes in
            let bitmap = try #require(
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue))
            bitmap.translateBy(x: 0, y: CGFloat(height))
            bitmap.scaleBy(x: scale, y: -scale)
            bitmap.translateBy(x: label.frame.minX, y: label.frame.minY)
            label.layer.contentsScale = scale
            label.layer.setNeedsDisplay()
            label.layer.render(in: bitmap)
        }
        let drawn = alpha.indices.filter { alpha[$0] > 127 }
        let xs = drawn.map { $0 % width }
        let ys = drawn.map { $0 / width }
        let left = try #require(xs.min())
        let right = try #require(xs.max())
        let top = try #require(ys.min())
        let bottom = try #require(ys.max())
        return CGRect(
            x: Double(left) / scale, y: Double(top) / scale, width: Double(right + 1 - left) / scale,
            height: Double(bottom + 1 - top) / scale)
    }

    @Test func everyLetterHasApplesShape() throws {
        let screen = Size(width: 402, height: 874)
        for dark in [false, true] {
            for (letter, width, height, foot) in Self.apple {
                let ink = try ink(
                    letter, LayoutContext(device: .phone, layer: .letters), screen,
                    key: CGSize(width: 33.33, height: 43),
                    dark: dark)
                #expect(abs(ink.width - width) <= 0.35, "\(letter) is \(ink.width) wide, Apple's \(width)")
                #expect(abs(ink.height - height) <= 0.35, "\(letter) is \(ink.height) tall, Apple's \(height)")
                #expect(abs(43 - ink.maxY + foot - 13.67) <= 0.5, "\(letter) sits \(43 - ink.maxY + foot) up")
                #expect(abs(ink.midX - 33.33 / 2) <= 1.1, "\(letter)")
            }
        }
    }

    /// `ר` stands on the baseline: its height and how far above the key's bottom Apple's stands.
    @Test func lettersStandOnApplesBaselineOnEveryDevice() throws {
        let keys: [(DeviceClass, Size, CGSize, height: Double, baseline: Double)] = [
            (.phone, Size(width: 402, height: 874), CGSize(width: 33.33, height: 43), 12.99, 13.67),
            (.phone, Size(width: 440, height: 956), CGSize(width: 37.33, height: 45), 12.99, 14.67),
            (.phone, Size(width: 874, height: 402), CGSize(width: 66.33, height: 32), 11.86, 8.33),
            (.compactPad, Size(width: 744, height: 1133), CGSize(width: 52.5, height: 55.5), 12.99, 9.5),
            (.compactPad, Size(width: 1133, height: 744), CGSize(width: 84.5, height: 75), 15.84, 14),
            (.pad, Size(width: 820, height: 1180), CGSize(width: 55, height: 55), 12.99, 9.5),
            (.pad, Size(width: 1180, height: 820), CGSize(width: 79, height: 73), 15.84, 13.5),
            (.largePad, Size(width: 1032, height: 1376), CGSize(width: 64, height: 61), 12.99, 22),
            (.largePad, Size(width: 1376, height: 1032), CGSize(width: 84.5, height: 79), 15.84, 29.5),
        ]
        for (device, screen, key, height, baseline) in keys {
            let context = LayoutContext(device: device, layer: .letters, isLandscape: screen.width > screen.height)
            let ink = try ink("ר", context, screen, key: key)
            #expect(abs(ink.height - height) <= 0.35, "\(device) \(screen.width): \(ink.height) tall")
            #expect(
                abs(key.height - ink.maxY - baseline) <= 0.5, "\(device) \(screen.width): \(key.height - ink.maxY) up")
        }
    }

    /// The popup over a pressed key, whose letter Apple draws at 38 on an iPhone.
    @Test func thePopupHasApplesSize() throws {
        let metrics = KeyboardMetrics.for(.phone, width: 402, height: 874, style: .ios27)
        let callout = CalloutView()
        for (letter, size) in [("ל", 38), ("a", 23 * 1.55)] {
            callout.show(
                letter, over: CGRect(x: 100, y: 100, width: 33.33, height: 43),
                in: CGRect(x: 0, y: 0, width: 402, height: 300), metrics: metrics,
                theme: .named(.apple, appearance: .automatic, dark: false, style: .ios27))
            let label = try #require(callout.subviews.compactMap { $0 as? UILabel }.first)
            #expect(abs(label.font.pointSize - size) < 0.01, "\(letter)")
        }
    }
}
