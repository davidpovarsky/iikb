import Testing

@testable import KeyboardCore

struct NivPadParityTests {
    @Test func padLanguageLayersAndDictation() {
        for (device, width, height) in [
            (DeviceClass.compactPad, 744.0, 1133.0), (.pad, 820, 1180), (.largePad, 1024, 1366),
        ] {
            for (w, h) in [(width, height), (height, width)] {
                for language in [Language.hebrew, .english] {
                    for layer in KeyboardLayer.allCases {
                        for enabled in [true, false] {
                            var settings = KeyboardSettings()
                            settings.languages = [language]
                            settings.dictationButton = enabled
                            var context = LayoutContext(
                                device: device, layer: layer, showsGlobe: true,
                                screen: Size(width: w, height: h), settings: settings)
                            context.showsLanguageSwitch = true
                            let geometry = KeyboardGeometry(
                                context, screen: Size(width: w, height: h), window: w, style: .ios27)
                            let keys = geometry.layout.keys
                            let row = geometry.grid.rows.last!
                            let actions = row.map { $0.key.action }
                            #expect(keys.filter { $0.action == .switchLanguage }.count == (layer == .letters ? 1 : 0))
                            #expect(keys.filter { $0.action == .nextKeyboard }.count == 1)
                            #expect(keys.filter { $0.action == .dictate }.count == (enabled ? 1 : 0))
                            if enabled, let space = actions.firstIndex(of: .space), space > 0 {
                                #expect(actions[space - 1] == .dictate)
                            }
                            #expect(actions.contains(.space))
                            #expect(actions.contains(.dismiss))
                            if layer != .letters {
                                #expect(actions.filter { $0 == .layer(.letters) }.count == 2)
                            }
                            for key in row {
                                #expect(key.frame.width > 0)
                                #expect(key.frame.x >= 0)
                                #expect(key.frame.x + key.frame.width <= w + 0.5)
                            }
                            for (a, b) in zip(row, row.dropFirst()) {
                                #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func padDefaultArrowFacesFollowTypingLanguage() {
        for language in [Language.english, .hebrew] {
            var face = KeyFaceContext(
                device: .pad, layer: .letters, kind: .text, shift: .off,
                returnKind: .default, returnEnabled: true)
            face.language = language
            #expect(
                KeyFace(Key(.tab), trailing: false, context: face).content
                    == .symbol(language == .hebrew ? "arrow.left.to.line" : "arrow.right.to.line"))
            #expect(
                KeyFace(Key(.return), trailing: true, context: face).content
                    == .symbol(language == .hebrew ? "return.right" : "return.left"))
            #expect(KeyFace(Key(.dictate), trailing: false, context: face).content == .symbol("mic"))
        }
    }

    @Test func hebrewNumericRowsMatchMeasuredApplePad() {
        // Stock iPad Air 11-inch M3, iPadOS 27.2 (24B8117), portrait.
        let reference: [(KeyboardLayer, [String])] = [
            (.numbers, ["1234567890", "!@#₪_-׳״()", "%…&;:=+/?"]),
            (.symbols, ["1234567890", "^$€£[]’”<>", "§|´*•{}\\~"]),
        ]
        for (layer, expected) in reference {
            for size in [Size(width: 820, height: 1180), Size(width: 1180, height: 820)] {
                var settings = KeyboardSettings()
                settings.languages = [.hebrew]
                var context = LayoutContext(
                    device: .pad, layer: layer, showsGlobe: true, screen: size, settings: settings)
                context.showsLanguageSwitch = true
                let g = KeyboardGeometry(context, screen: size, style: .ios27)
                let rows = g.layout.rows
                #expect(rows.count == 4)
                for i in 0..<3 {
                    let row = rows[i].compactMap { item -> String? in
                        guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
                        return value
                    }.joined()
                    #expect(row == expected[i])
                }
                #expect(g.grid.rows[0].first?.key.action == .tab)
                #expect(g.grid.rows[0].last?.key.action == .delete)
                #expect(g.grid.rows[1].first?.key.action == (layer == .numbers ? .undo : .redo))
                #expect(g.grid.rows[2].first?.key.action == .layer(layer == .numbers ? .symbols : .numbers))
                #expect(g.grid.rows[2].last?.key.action == .return)
                #expect(g.layout.keys.filter { $0.action == .layer(.letters) }.count == 2)
                #expect(!g.layout.keys.contains { $0.action == .switchLanguage })
                for row in g.grid.rows {
                    for k in row {
                        #expect(k.frame.width > 0)
                        #expect(k.frame.x >= 0 && k.frame.x + k.frame.width <= size.width + 0.5)
                    }
                    for (a, b) in zip(row, row.dropFirst()) {
                        #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5)
                    }
                }
                if size.width == 820 {
                    for (row, centers) in [
                        (0, [103.5, 168.5, 233.5, 298.5, 363.5, 428.25, 493.0, 558.0, 623.0, 688.0]),
                        (1, [136.0, 201.0, 266.0, 331.0, 395.75, 460.5, 525.5, 590.5, 655.5, 720.5]),
                        (2, [168.5, 233.5, 298.5, 363.5, 428.25, 493.0, 558.0, 623.0, 688.0]),
                    ] {
                        let keys = g.grid.rows[row].filter { k in
                            if case .character = k.key.action { return true }
                            return false
                        }
                        #expect(keys.count == centers.count)
                        for (key, x) in zip(keys, centers) {
                            #expect(
                                abs(key.frame.midX - x) <= 5, "\(layer) row \(row) center \(key.frame.midX) vs \(x)")
                        }
                    }
                }
            }
        }
    }

    @Test func englishNumericRowsRemainUnchanged() {
        for layer in [KeyboardLayer.numbers, .symbols] {
            var settings = KeyboardSettings()
            settings.languages = [.english]
            let context = LayoutContext(
                device: .pad, layer: layer, screen: Size(width: 820, height: 1180), settings: settings)
            let rows = Layouts.layout(for: context).rows
            func chars(_ i: Int) -> String {
                rows[i].compactMap { item -> String? in
                    guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
                    return value
                }.joined()
            }
            #expect(chars(0) == "1234567890")
            #expect(chars(1) == (layer == .numbers ? #"@#$&*()'""# : "€£¥_^[]{}"))
            #expect(chars(2) == (layer == .numbers ? "%-+=/;:,." : "§|~…\\<>!?"))
        }
    }

    @Test func actualHebrewLayerKeysInsertScalarsAndMatchAppleTransitions() {
        // Measured by StockSymbolProbe.testNativeScalarPairs on iPadOS 27.2.
        let expected: [String: String] = [
            "(": ")", ")": "(", "[": "]", "]": "[", "{": "}", "}": "{", "<": ">", ">": "<",
        ]
        for layer in [KeyboardLayer.numbers, .symbols] {
            for smart in [true, false] {
                var settings = KeyboardSettings()
                settings.languages = [.hebrew]
                settings.autoCapitalization = false
                settings.autoCorrection = false
                settings.smartPunctuation = smart
                let context = LayoutContext(
                    device: .pad, layer: layer, screen: Size(width: 820, height: 1180), settings: settings)
                for key in Layouts.layout(for: context).keys {
                    guard case .character(let glyph) = key.action else { continue }
                    var engine = TypingEngine()
                    engine.settings = settings
                    let doc = TestDocument("שלום ")
                    engine.documentChanged(doc)
                    engine.perform(.layer(layer), in: doc)
                    engine.handle(.type(key, Tap(x: 0, y: 0, key: glyph)), in: doc)
                    #expect(doc.text == "שלום " + (expected[glyph] ?? glyph))
                    #expect(engine.layer == (glyph == "׳" || glyph == "’" ? .letters : layer))
                    #expect(!doc.text.unicodeScalars.contains { [0x200E, 0x200F, 0x202E].contains($0.value) })
                }
            }
        }
        var engine = TypingEngine()
        engine.settings.languages = [.hebrew]
        let doc = TestDocument("שלום ")
        engine.documentChanged(doc)
        engine.perform(.layer(.symbols), in: doc)
        engine.handle(.type(Key.character(">"), Tap(x: 0, y: 0, key: ">")), in: doc)
        engine.handle(.type(Key.character("<"), Tap(x: 0, y: 0, key: "<")), in: doc)
        engine.handle(.paste("<literal>"), in: doc)
        #expect(doc.text == "שלום <><literal>")
    }

    @Test func hebrewNumericFlicksMatchStockSecondaryRows() {
        // Secondary glyphs are measured from the stock screenshot, not inferred from the English layout.
        let primary = ["!@#₪_-׳״()", "%…&;:=+/?"]
        let secondary = ["^$€£[]’”<>", "§|´*•{}\\~"]
        let logical = ["[": "]", "]": "[", "{": "}", "}": "{", "<": ">", ">": "<"]
        for smart in [true, false] {
            var settings = KeyboardSettings()
            settings.languages = [.hebrew]
            settings.autoCorrection = false
            settings.autoCapitalization = false
            settings.smartPunctuation = smart
            let context = LayoutContext(
                device: .pad, layer: .numbers, screen: Size(width: 820, height: 1180), settings: settings)
            let layout = Layouts.layout(for: context)
            for (a, b) in zip(primary, secondary) {
                for (p, s) in zip(a, b) {
                    let glyph = String(s)
                    let key = layout.keys.first { $0.action == .character(String(p)) }!
                    #expect(key.secondary == glyph)
                    #expect(key.text(shifted: false, flicked: true) == glyph)
                    var engine = TypingEngine()
                    engine.settings = settings
                    let doc = TestDocument("שלום ")
                    engine.documentChanged(doc)
                    engine.perform(.layer(.numbers), in: doc)
                    engine.handle(.type(key, Tap(x: 0, y: 0, key: glyph)), in: doc)
                    #expect(doc.text == "שלום " + (logical[glyph] ?? glyph))
                    #expect(engine.layer == (glyph == "’" ? .letters : .numbers))
                }
            }
        }
    }

    @Test func compactHebrewRowsMatchStockMini() {
        let reference: [(KeyboardLayer, [String])] = [
            (.letters, [",.קראטוןםפ", "שדגכעיחלךף", "זסבהנמצתץ"]),
            (.numbers, ["1234567890", "!@#₪_-׳״()", "%…&;:=+/?"]),
            (.symbols, ["1234567890", "^$€£[]’”<>", "§|´*•{}\\~"]),
        ]
        for (layer, rows) in reference {
            for size in [Size(width: 756, height: 1158), Size(width: 1158, height: 756)] {
                var settings = KeyboardSettings()
                settings.languages = [.hebrew]
                var context = LayoutContext(
                    device: .compactPad, layer: layer, showsGlobe: true, screen: size, settings: settings)
                context.showsLanguageSwitch = true
                let g = KeyboardGeometry(context, screen: size, style: .ios27)
                #expect(g.layout.rows.count == 4)
                #expect(!g.layout.keys.contains { $0.action == .tab })
                for (i, expected) in rows.enumerated() {
                    let keys = g.grid.rows[i].filter { k in
                        if case .character = k.key.action { return true }
                        return false
                    }
                    #expect(keys.compactMap { $0.key.text(shifted: false) }.joined() == expected)
                    if size.width == 756 {
                        let offset = i == 0 ? 0.0 : i == 1 ? 0.5 : 1.0
                        for (n, k) in keys.enumerated() {
                            let x = 3.0 + (Double(n) + offset + 0.5) * (756.0 / 11.5)
                            #expect(abs(k.frame.midX - x) <= 5)
                        }
                    }
                }
                #expect(g.grid.rows[0].last?.key.action == .delete)
                if layer != .letters {
                    #expect(
                        g.layout.keys.filter { $0.action == .layer(layer == .numbers ? .symbols : .numbers) }.count == 2
                    )
                    #expect(g.layout.keys.filter { $0.action == .layer(.letters) }.count == 2)
                    #expect(g.grid.rows.last?.contains { $0.key.action == (layer == .numbers ? .undo : .redo) } == true)
                }
                for row in g.grid.rows {
                    for k in row {
                        #expect(k.frame.width > 0 && k.frame.x >= 0 && k.frame.x + k.frame.width <= size.width + 0.5)
                    }
                    for (a, b) in zip(row, row.dropFirst()) { #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5) }
                }
            }
        }
    }

    @Test func largeHebrewRowsMatchStock13InchPad() {
        let reference: [(KeyboardLayer, [String])] = [
            (.letters, ["§1234567890-=", "/’קראטוןםפ[]", "שדגכעיחלךף," + "ֿ", ";זסבהנמצתץ."]),
            (.numbers, ["§1234567890<>", "[]{}#%^*+=\\|", "-/:;()₪&@€£~", "….,?!’”_$"]),
            (.symbols, ["§1234567890<>", "[]{}#%^*+=\\|", "-/:;()₪&@€£~", "….,?!’”_$"]),
        ]
        for (layer, rows) in reference {
            for size in [Size(width: 1032, height: 1376), Size(width: 1376, height: 1032)] {
                var settings = KeyboardSettings()
                settings.languages = [.hebrew]
                var context = LayoutContext(
                    device: .largePad, layer: layer, showsGlobe: true, screen: size, settings: settings)
                context.showsLanguageSwitch = true
                let g = KeyboardGeometry(context, screen: size, style: .ios27)
                #expect(g.layout.rows.count == 5)
                #expect(g.layout.shortRows == 1)
                for (i, expected) in rows.enumerated() {
                    let keys = g.grid.rows[i].filter { k in
                        if case .character = k.key.action { return true }
                        return false
                    }
                    #expect(keys.compactMap { $0.key.text(shifted: false) }.joined() == expected)
                    if size.width == 1032 {
                        let offset = [0.0, 1.54, 1.77, layer == .letters ? 1.27 : 3.27][i]
                        for (n, k) in keys.enumerated() {
                            let x = 0.5 + (Double(n) + offset + 0.5) * 71
                            #expect(abs(k.frame.midX - x) <= 5)
                        }
                    }
                }
                if layer != .letters {
                    #expect(g.layout.keys.filter { $0.action == .layer(.letters) }.count == 2)
                    #expect(!g.layout.keys.contains { $0.action == .layer(.symbols) || $0.action == .layer(.numbers) })
                    #expect(g.grid.rows[2].first?.key.action == .undo)
                    #expect(g.grid.rows[3].first?.key.action == .redo)
                }
                for row in g.grid.rows {
                    for k in row {
                        #expect(k.frame.width > 0 && k.frame.x >= 0 && k.frame.x + k.frame.width <= size.width + 0.5)
                    }
                    for (a, b) in zip(row, row.dropFirst()) { #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5) }
                }
            }
        }
    }

    @Test func hebrewPhoneLayersMatchStockWithIsraeliCurrency() {
        let reference: [(KeyboardLayer, [String])] = [
            (.numbers, ["1234567890", "-/:;()₪&@״", ".,?!׳"]),
            (.symbols, ["[]{}#%^*+=", "_\\|~<>$€£•", ".,?!’"]),
        ]
        var settings = KeyboardSettings()
        settings.languages = [.hebrew]
        let region = Region(code: "IL", currency: "ILS")
        for (layer, expected) in reference {
            for size in [Size(width: 402, height: 874), Size(width: 874, height: 402)] {
                var context = LayoutContext(
                    device: .phone, layer: layer, showsGlobe: true, screen: size,
                    settings: settings, region: region)
                context.showsLanguageSwitch = true
                let g = KeyboardGeometry(context, screen: size, style: .ios27)
                #expect(g.layout.rows.count == 4)
                for (i, row) in expected.enumerated() {
                    #expect(g.grid.rows[i].compactMap { $0.key.text(shifted: false) }.joined() == row)
                }
                #expect(g.layout.keys.filter { $0.action == .layer(.letters) }.count == 1)
                #expect(!g.layout.keys.contains { $0.action == .switchLanguage })
                for row in g.grid.rows {
                    for k in row {
                        #expect(k.frame.width > 0 && k.frame.x >= 0 && k.frame.x + k.frame.width <= size.width + 0.5)
                    }
                    for (a, b) in zip(row, row.dropFirst()) { #expect(a.frame.x + a.frame.width <= b.frame.x + 0.5) }
                }
            }
        }
    }
}
