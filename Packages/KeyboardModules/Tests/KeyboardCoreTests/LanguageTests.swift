import Testing

@testable import KeyboardCore

struct LanguageTests {
    /// With nothing picked, iikb types English on QWERTY, and its touch models keep the names they had before languages.
    @Test func theDefaultsAreEnglishOnQwerty() {
        let settings = KeyboardSettings()
        #expect(settings.languages == [.english] && settings.layout == nil && settings.letters == .qwerty)
        let context = LayoutContext(
            device: .phone, layer: .letters, screen: Size(width: 466, height: 678), settings: settings)
        #expect(context.languages == [.english] && context.letters == .qwerty)
        #expect(context.signature == "phone-portrait-letters")
    }

    /// Several languages at once: the keys are the first's until a layout of any of them is picked, the language that
    /// layout is laid out for leads its long presses, and each key offers what any of them writes.
    @Test func severalLanguagesShareOneKeyboard() {
        var settings = KeyboardSettings()
        settings.languages = [.english, .german, .english]
        #expect(settings.languages == [.english, .german])
        #expect(settings.letters == .qwerty)
        #expect(settings.layouts == [.qwerty, .azerty, .qwertz, .dvorak, .colemak, .colemakDH, .workman, .german])
        let context = {
            LayoutContext(device: .phone, layer: .letters, screen: Size(width: 402, height: 874), settings: settings)
        }
        #expect(context().languages == [.english, .german])
        let alone = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters))
        let both = Layouts.layout(for: context())
        let alternates = { (layout: KeyboardLayout, key: String) in
            layout.rows.flatMap { $0 }.compactMap { item -> [String]? in
                guard case .key(let found) = item, found.label == key else { return nil }
                return found.alternates
            }.first ?? []
        }
        #expect(alternates(both, "a") == alternates(alone, "a"))
        #expect(alternates(both, "u").contains("ü") && alternates(both, "s").contains("ß"))
        settings.languages = [.english, .swedish]
        #expect(alternates(Layouts.layout(for: context()), "k") == ["k", "ǩ", "ḵ", "ķ"])
        settings.languages = [.english, .german]
        settings.layout = "german"
        #expect(settings.letters == .german && context().languages == [.german, .english])
        settings.languages = []
        #expect(settings.languages == [.english])
    }

    /// A language's own layout comes first, and a layout it doesn't offer falls back to it.
    @Test func aLanguageOffersApplesLayoutsItsOwnFirst() {
        var settings = KeyboardSettings()
        settings.languages = [.named("de")]
        #expect(settings.letters == .german)
        settings.layout = "qwerty"
        #expect(settings.letters == .qwerty)
        settings.languages = [.named("sv")]
        #expect(settings.letters == .swedish)
        settings.languages = [.named("xx")]
        #expect(settings.languages == [.english])
        #expect(
            Language.all.map(\.name) == [
                "English", "Español", "Français", "Deutsch", "Português", "Italiano", "Svenska", "עברית",
            ])
    }

    /// Taps learned on one layout's letters stay with it: a QWERTZ z never takes a QWERTY z's aim.
    @Test func eachLayoutsLettersLearnApart() {
        var settings = KeyboardSettings()
        settings.languages = [.named("de")]
        let context = { (layer: KeyboardLayer) in
            LayoutContext(device: .phone, layer: layer, screen: Size(width: 402, height: 874), settings: settings)
        }
        #expect(context(.letters).signature == "phone-portrait-letters-german")
        #expect(context(.numbers).signature == "phone-portrait-numbers")
        let kept = LayoutContext(signature: context(.letters).signature)
        #expect(kept?.letters == .german && kept?.languages == [.german])
        #expect(LayoutContext(signature: "phone-portrait-letters")?.letters == .qwerty)
    }

    private func letters(_ layout: KeyboardLayout) -> [String] {
        layout.rows.dropLast().map { row in
            row.compactMap { item -> String? in
                guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
                return value
            }.joined()
        }
    }

    private func context(_ language: String, _ layout: String? = nil, screen: Size = Size(width: 402, height: 874))
        -> LayoutContext
    {
        var settings = KeyboardSettings()
        settings.languages = [.named(language)]
        settings.layout = layout
        return LayoutContext(device: .phone, layer: .letters, screen: screen, settings: settings)
    }

    /// Each language's own letters on an iPhone, as Apple's keyboard sets them out.
    @Test func eachLanguagesLettersAreApples() {
        #expect(letters(Layouts.layout(for: context("es"))) == ["qwertyuiop", "asdfghjklñ", "zxcvbnm"])
        #expect(letters(Layouts.layout(for: context("de"))) == ["qwertzuiopü", "asdfghjklöä", "yxcvbnm"])
        #expect(letters(Layouts.layout(for: context("fr"))) == ["azertyuiop", "qsdfghjklm", "wxcvbn'"])
        #expect(letters(Layouts.layout(for: context("sv"))) == ["qwertyuiopå", "asdfghjklöä", "zxcvbnm"])
        #expect(letters(Layouts.layout(for: context("it"))) == letters(Layouts.layout(for: context("en"))))
    }

    /// Swedish's eleven keys a row narrow every letter to fit, and shift and delete with them, while the bottom row keeps
    /// its width. German's eleven keep English's shift and delete.
    @Test func elevenKeysNarrowTheLettersAndNothingElse() {
        let grid = { (language: String) in
            KeyboardGeometry(context(language), screen: Size(width: 402, height: 874), style: .ios27).grid
        }
        let english = grid("en")
        let swedish = grid("sv")
        let q = (english.frame(of: "q")!, swedish.frame(of: "q")!)
        #expect(abs(q.1.width + 6 - (q.0.width + 6) * 10 / 11) < 0.01)
        #expect(
            abs(
                swedish.frame(of: "å")!.x + swedish.frame(of: "å")!.width
                    - (english.frame(of: "p")!.x + english.frame(of: "p")!.width)) < 0.01)
        let bottom = { (grid: KeyGrid) in grid.rows.last!.map(\.frame) }
        #expect(bottom(english) == bottom(swedish))
        let shift = { (grid: KeyGrid) in grid.rows[2].first!.frame }
        #expect(abs(shift(swedish).width + 6 - (shift(english).width + 6) * 10 / 11) < 0.01)
        #expect(abs(shift(grid("de")).width - shift(english).width) < 0.01)
    }

    /// The open Duo's split halves each row, the key between the hands on both halves where a row is odd.
    @Test func theSplitHalvesEachLanguagesRows() {
        var settings = KeyboardSettings()
        settings.split = true
        settings.languages = [.named("sv")]
        let open = LayoutContext(
            device: .phone, layer: .letters, screen: Duo.Screen.openLandscape.size, settings: settings)
        #expect(open.isSplit)
        #expect(letters(Layouts.layout(for: open)) == ["qwertyyuiopå", "asdfghhjklöä", "zxcvvbnm"])
        settings.languages = [.named("es")]
        let spanish = LayoutContext(
            device: .phone, layer: .letters, screen: Duo.Screen.openLandscape.size, settings: settings)
        #expect(letters(Layouts.layout(for: spanish)) == ["qwertyuiop", "asdfghjklñ", "zxcvvbnm"])
        settings.languages = [.named("en")]
        let english = LayoutContext(
            device: .phone, layer: .letters, screen: Duo.Screen.openLandscape.size, settings: settings)
        #expect(letters(Layouts.layout(for: english)) == ["qwertyuiop", "asdfgghjkl", "zxcvvbnm"])
    }

    private func alternates(_ character: String, _ language: String, layer: KeyboardLayer = .letters) -> [String] {
        var settings = KeyboardSettings()
        settings.languages = [.named(language)]
        let context = LayoutContext(
            device: .phone, layer: layer, screen: Size(width: 402, height: 874), settings: settings)
        for row in Layouts.layout(for: context).rows {
            for case .key(let key) in row where key.action == .character(character) { return key.alternates }
        }
        return []
    }

    /// A long press opens on the key's own letter with the language's likeliest beside it, toward the middle, and
    /// leaves out letters the language has a key for.
    @Test func eachLanguageLongPressesAsApplesDoes() {
        #expect(alternates("a", "es") == ["a", "á", "ª", "à", "ä", "â", "ã", "å", "ą", "æ", "ā"])
        #expect(alternates("a", "de") == ["a", "à", "á", "â", "æ", "ã", "å", "ā"])
        #expect(alternates("o", "fr") == ["ō", "ø", "õ", "ó", "ò", "ö", "º", "œ", "ô", "o"])
        #expect(alternates("ä", "sv") == ["æ", "ä"])
        #expect(alternates("a", "en") == Alternates.for("a"))
        #expect(alternates("\"", "de", layer: .numbers) == ["»", "«", "”", "“", "„", "\""])
    }

    @Test func hebrewLettersOnEveryDevice() {
        let expected = Set("קראטוןםפשדגכעיחלךףזסבהנמצתץ")
        var settings = KeyboardSettings()
        settings.languages = [.hebrew]
        #expect(settings.letters == .hebrew)
        for device in DeviceClass.allCases {
            let context = LayoutContext(
                device: device, layer: .letters,
                screen: Size(width: 402, height: 874), settings: settings)
            let keys = Layouts.layout(for: context).rows.flatMap { $0 }.compactMap { item -> String? in
                guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
                return value
            }
            let actual = Set(keys.joined().filter { $0.isLetter })
            #expect(actual == expected)
        }
        #expect(letters(Layouts.layout(for: context("he"))) == ["קראטוןםפ", "שדגכעיחלךף", "זסבהנמצתץ"])
    }

    private func padRows(_ language: String) -> [String] {
        var settings = KeyboardSettings()
        settings.languages = [.named(language)]
        let context = LayoutContext(
            device: .pad, layer: .letters, screen: Size(width: 834, height: 1210), settings: settings)
        return letters(Layouts.layout(for: context))
    }

    /// An 11-inch iPad's letters per language as Apple's keyboard sets them out, punctuation and ß included.
    @Test func eachLanguagesPadLettersAreApples() {
        #expect(padRows("de") == ["qwertzuiopü", "asdfghjklöä", "yxcvbnm,.ß"])
        #expect(padRows("sv") == ["qwertyuiopå", "asdfghjklöä", "zxcvbnm,."])
        #expect(padRows("es") == ["qwertyuiop", "asdfghjklñ", "zxcvbnm,."])
        #expect(padRows("fr") == ["azertyuiop", "qsdfghjklm", "wxcvbn',."])
        #expect(padRows("it") == padRows("en"))
    }

    /// Apple's German iPad keys measured in the simulator: 11 a row at 60 points apart, the bottom row unchanged.
    @Test func germanPadKeysAreApplesWidths() {
        let grid = { (language: String) in
            var settings = KeyboardSettings()
            settings.languages = [.named(language)]
            let context = LayoutContext(
                device: .pad, layer: .letters, screen: Size(width: 834, height: 1210), settings: settings)
            return KeyboardGeometry(context, screen: Size(width: 834, height: 1210), style: .ios27).grid
        }
        let english = grid("en")
        let german = grid("de")
        let pitch = { (grid: KeyGrid) in grid.frame(of: "w")!.x - grid.frame(of: "q")!.x }
        #expect(abs(pitch(english) - 66) < 0.5)
        #expect(abs(pitch(german) - 60) < 0.5)
        #expect(abs(german.frame(of: "q")!.x - 69) < 1)
        for (a, b) in zip(english.rows.last!, german.rows.last!) {
            #expect(
                abs(a.frame.x - b.frame.x) < 0.01 && abs(a.frame.width - b.frame.width) < 0.01, "\(a.frame) \(b.frame)")
        }
    }

    /// A 13-inch iPad types each language on its Magic Keyboard layout, Apple's 13-inch keyboard's.
    @Test func eachLanguagesLargePadIsItsMagicKeyboard() {
        let rows = { (language: String) -> [String] in
            var settings = KeyboardSettings()
            settings.languages = [.named(language)]
            let context = LayoutContext(
                device: .largePad, layer: .letters, screen: Size(width: 1032, height: 1376), settings: settings)
            return Layouts.layout(for: context).rows.dropLast().map { row in
                row.compactMap { item -> String? in
                    guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
                    return value
                }.joined()
            }
        }
        #expect(rows("de") == ["^1234567890ß´", "qwertzuiopü+", "asdfghjklöä#", "<yxcvbnm,.-"])
        #expect(rows("it")[2] == "asdfghjklòàù")
        #expect(rows("fr")[0] == "@&é\"'(§è!çà)-")
        #expect(rows("pt") == rows("en"))
    }

    /// Apple's iPad mini keys per language, measured in the simulator: German's 11 a row 59.5 points apart, Swedish's
    /// 57.5, English's 66.5, and a flick of the 11-inch's.
    @Test func eachLanguagesMiniKeysAreApples() {
        let grid = { (language: String) in
            var settings = KeyboardSettings()
            settings.languages = [.named(language)]
            let screen = Size(width: 744, height: 1133)
            let context = LayoutContext(device: .compactPad, layer: .letters, screen: screen, settings: settings)
            return (
                KeyboardGeometry(context, screen: screen, style: .ios27).grid, letters(Layouts.layout(for: context))
            )
        }
        let pitch = { (grid: KeyGrid) in grid.frame(of: "w")!.x - grid.frame(of: "q")!.x }
        let (english, _) = grid("en")
        let (german, germanRows) = grid("de")
        let (swedish, _) = grid("sv")
        #expect(abs(pitch(english) - 66.5) < 0.5)
        #expect(abs(pitch(german) - 59.5) < 0.5)
        #expect(abs(pitch(swedish) - 57.5) < 0.5)
        #expect(germanRows == ["qwertzuiopü", "asdfghjklöä", "yxcvbnm,.ß"])
        #expect(abs(german.frame(of: "a")!.x - 24) < 1 && abs(swedish.frame(of: "z")!.x - 75) < 1)
    }

    /// Apple's accent keys, read off them in the simulator: French's ’ key on an iPhone accents the letter before it, a
    /// 13-inch iPad's ´ ˋ ˆ ¨ wait for the next letter, while German's ^, its other keys and Italian's type straight away.
    @Test func accentKeysWaitForTheNextLetter() {
        let key = { (character: String, language: String, device: DeviceClass) -> Key? in
            var settings = KeyboardSettings()
            settings.languages = [.named(language)]
            let screen = device == .largePad ? Size(width: 1032, height: 1376) : Size(width: 402, height: 874)
            let context = LayoutContext(device: device, layer: .letters, screen: screen, settings: settings)
            for row in Layouts.layout(for: context).rows {
                for case .key(let key) in row where key.action == .character(character) { return key }
            }
            return nil
        }
        let french = key("'", "fr", .phone)
        #expect(french?.text(shifted: true) == "´" && french?.text(shifted: false) == "'")
        #expect(french?.accentsLetterBefore == true && french?.isDeadKey == false)
        #expect(key("^", "de", .largePad)?.isDeadKey == false && key("´", "de", .largePad)?.isDeadKey == true)
        #expect(key("ˋ", "es", .largePad)?.isDeadKey == true && key("ˆ", "fr", .largePad)?.isDeadKey == true)
        #expect(key("¨", "sv", .largePad)?.isDeadKey == true && key("e", "sv", .largePad)?.isDeadKey == false)
        #expect(key("'", "fr", .largePad)?.text(shifted: true) == "4" && key("'", "fr", .largePad)?.isDeadKey == false)
        #expect(key("ì", "it", .largePad)?.isDeadKey == false)
        #expect(Accent.compose("´", "e") == "é" && Accent.compose("ˆ", "o") == "ô" && Accent.compose("¨", "u") == "ü")
        #expect(Accent.compose("ˋ", "A") == "À" && Accent.compose("´", "q") == nil && Accent.compose("´", " ") == nil)
        #expect(Accent.compose("^", "o") == nil)
    }
}
