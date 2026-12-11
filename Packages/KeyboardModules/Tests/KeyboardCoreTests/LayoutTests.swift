import Testing

@testable import KeyboardCore

struct LayoutTests {
    private func characters(_ layout: KeyboardLayout, row: Int) -> String {
        layout.rows[row].compactMap { item -> String? in
            guard case .key(let key) = item, case .character(let value) = key.action else { return nil }
            return value
        }.joined()
    }

    @Test func phoneLettersMatchQwerty() {
        let layout = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters))
        #expect(characters(layout, row: 0) == "qwertyuiop")
        #expect(characters(layout, row: 1) == "asdfghjkl")
        #expect(characters(layout, row: 2) == "zxcvbnm")
        #expect(!layout.keys.contains { $0.action == .nextKeyboard })
    }

    /// On iPhone Duo iOS gives a third-party keyboard 452pt of the 466pt screen, 7pt in from each side; Apple's keys,
    /// measured in the iOS 27.1 simulator, sit 46pt apart with q centered 26.5pt and p 439.7pt from the screen's edge.
    @Test func keysSitWhereApplesDoOnIPhoneDuo() {
        let context = LayoutContext(device: .phone, layer: .letters)
        let metrics = KeyboardMetrics.for(.phone, width: 466, height: 678).fitted(screen: 466, window: 452)
        let grid = KeyGrid(
            Layouts.layout(for: context), width: 452, metrics: metrics.grid, signature: context.signature)
        let center = { (label: String) in 7 + grid.frame(of: label)!.x + grid.frame(of: label)!.width / 2 }
        #expect(abs(center("q") - 26.5) <= 1 && abs(center("p") - 439.7) <= 1)
        #expect(
            KeyboardMetrics.for(.phone, width: 402, height: 874).fitted(screen: 402, window: 402)
                == KeyboardMetrics.for(.phone, width: 402, height: 874))
    }

    @Test func theOpenDuoInLandscapeOpensTheListOfKeyboards() {
        var settings = KeyboardSettings()
        let on = { (width: Double, height: Double) in
            LayoutContext(
                device: .phone, layer: .letters, showsGlobe: true, screen: Size(width: width, height: height),
                settings: settings)
        }
        for globe in GlobeKey.allCases {
            settings.globeKey = globe
            let open = on(951, 669)
            #expect(
                Layouts.layout(for: open).rows.last!.first == .key(Key(.nextKeyboard, width: .pitch(0.93))), "\(globe)")
            #expect(!open.moreMenu.contains(.nextKeyboard) && !open.menu.contains(.nextKeyboard), "\(globe)")
            #expect(!open.globeSendsLift(leftKey: false) && open.globeSendsLift(leftKey: true), "\(globe)")
            for (width, height) in [(669.0, 951.0), (466.0, 678.0), (678.0, 466.0), (402.0, 874.0)] {
                #expect(on(width, height).globeSendsLift(leftKey: false), "\(globe) \(width)×\(height)")
            }
        }
        #expect(LayoutContext(device: .pad, layer: .letters, showsGlobe: true).globeSendsLift(leftKey: false))
        settings.micKey = true
        #expect(on(951, 669).moreMenu.contains(.nextKeyboard), "the record button holds the globe's place")
    }

    /// Where iOS wants a way to the next keyboard, an iPhone's globe sits left of 123, away from the emoji key: as a
    /// spacer by default, with Next Keyboard in the menu, or switching keyboards, out of the menu; hidden, only the menu
    /// offers it.
    @Test func thePhonesGlobeSitsLeftOf123OrInTheMenu() {
        var settings = KeyboardSettings()
        let duo = {
            LayoutContext(
                device: .phone, layer: .letters, showsGlobe: true, screen: Size(width: 466, height: 678),
                settings: settings)
        }
        for layer in KeyboardLayer.allCases {
            var context = duo()
            context.layer = layer
            let row = Layouts.layout(for: context).rows.last!.compactMap {
                if case .key(let key) = $0 { key.action } else { nil }
            }
            #expect(
                row.prefix(3) == [.globeSpacer, .layer(layer == .letters ? .numbers : .letters), .emoji], "\(layer)")
        }
        #expect(duo().moreMenu.contains(.nextKeyboard) && duo().menu.contains(.nextKeyboard))
        settings.globeKey = .switches
        #expect(Layouts.layout(for: duo()).rows.last!.first == .key(Key(.nextKeyboard, width: .pitch(0.93))))
        #expect(!duo().moreMenu.contains(.nextKeyboard))
        settings.globeKey = .hidden
        #expect(
            !Layouts.layout(for: duo()).keys.contains { [.nextKeyboard, .globeSpacer].contains($0.action) }
                && duo().moreMenu.contains(.nextKeyboard))
        settings.split = true
        for globe in [GlobeKey.switches, .spacer] {
            settings.globeKey = globe
            let split = LayoutContext(
                device: .phone, layer: .letters, showsGlobe: true, screen: Size(width: 951, height: 669),
                settings: settings)
            #expect(split.isSplit && Layouts.layout(for: split).rows.last!.first == .key(Key(split.globe)), "\(globe)")
        }
        let faceID = LayoutContext(
            device: .phone, layer: .letters, screen: Size(width: 402, height: 874), settings: KeyboardSettings())
        #expect(
            !Layouts.layout(for: faceID).keys.contains { $0.action == .nextKeyboard },
            "iOS draws its own globe under the keys")
    }

    /// With Settings' Record Key on, the record button takes the globe's place left of 123, split or not, on every
    /// iPhone, and the globe goes to the menu.
    @Test func theRecordKeyTakesTheGlobesPlace() {
        var settings = KeyboardSettings()
        settings.micKey = true
        for (width, height) in [(466.0, 678.0), (402, 874), (951, 669)] {
            for split in [false, true] {
                settings.split = split
                let context = LayoutContext(
                    device: .phone, layer: .letters, showsGlobe: true, screen: Size(width: width, height: height),
                    settings: settings)
                let row = Layouts.layout(for: context).rows.last!.compactMap {
                    if case .key(let key) = $0 { key.action } else { nil }
                }
                #expect(
                    row.prefix(2) == [.dictate, .layer(.numbers)] && !row.contains(.nextKeyboard)
                        && !row.contains(.globeSpacer), "\(width)×\(height)\(split ? " split" : "")")
                #expect(context.moreMenu.contains(.nextKeyboard), "\(width)×\(height)")
            }
        }
        let pad = LayoutContext(
            device: .pad, layer: .letters, showsGlobe: true, screen: Size(width: 834, height: 1194), settings: settings)
        #expect(
            Layouts.layout(for: pad).keys.filter { $0.action == .dictate }.count == 1,
            "an iPad keeps one mic beside space")
    }

    @Test func theNextKeyboardIsInAPhonesMenusAndAPadsKeys() {
        let phone = LayoutContext(device: .phone, layer: .letters, showsGlobe: true)
        #expect(!Layouts.layout(for: phone).keys.contains { $0.action == .nextKeyboard })
        #expect(phone.moreMenu == [.pick(.left), .pick(.off), .pick(.right), .nextKeyboard, .settings])
        #expect(phone.menu == phone.moreMenu)
        let open = LayoutContext(device: .phone, layer: .letters, showsGlobe: true, isOpen: true)
        #expect(open.moreMenu == [.nextKeyboard, .settings] && open.menu == [.keep, .nextKeyboard, .settings])
        #expect(
            LayoutContext(device: .phone, layer: .letters).moreMenu == [
                .pick(.left), .pick(.off), .pick(.right), .settings,
            ])
        let pad = LayoutContext(device: .pad, layer: .letters, showsGlobe: true)
        #expect(Layouts.layout(for: pad).keys.contains { $0.action == .nextKeyboard } && pad.moreMenu == [.settings])
    }

    /// Layouts and Settings open from holding 123 on every iPhone, and the bar's More button shows unless Settings hides
    /// the leading button; an iPad, with no hold menu, always keeps its button.
    @Test func theLeadingButtonShowsUnlessHidden() {
        var settings = KeyboardSettings()
        let open = { (device: DeviceClass) in
            LayoutContext(
                device: device, layer: .letters, showsGlobe: true, screen: Size(width: 402, height: 874),
                settings: settings)
        }
        #expect(!open(.phone).menu.isEmpty && open(.phone).showsMoreButton)
        settings.leadingButton = .hidden
        #expect(!open(.phone).menu.isEmpty && !open(.phone).showsMoreButton)
        #expect(open(.pad).menu.isEmpty && open(.pad).showsMoreButton)
    }

    @Test func emailAndURLBottomRows() {
        let email = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters, kind: .email))
        #expect(characters(email, row: 3) == "@.")
        let url = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters, kind: .url))
        #expect(characters(url, row: 3) == "./.com")
    }

    /// The emoji key is the one Bassim taps most: every field has it, beside 123.
    @Test func everyFieldHasTheEmojiKey() {
        for kind in [InputKind.text, .email, .url, .twitter, .webSearch] {
            for landscape in [false, true] {
                let context = LayoutContext(
                    device: .phone, layer: .letters, kind: kind, isLandscape: landscape, showsEmoji: true)
                let row = Layouts.layout(for: context).rows.last!.compactMap { item -> Key? in
                    if case .key(let key) = item { key } else { nil }
                }
                #expect(row.prefix(2).map(\.action) == [.layer(.numbers), .emoji], "\(kind)")
                let grid = KeyGrid(
                    Layouts.layout(for: context), width: landscape ? 874 : 402,
                    metrics: KeyboardMetrics.for(.phone, width: landscape ? 874 : 402, height: landscape ? 402 : 874)
                        .grid)
                #expect(grid.rows.last!.allSatisfy { $0.frame.width > 30 }, "\(kind): every key has room")
            }
        }
    }

    @Test func everyLayoutHasDeleteAndReturnOrLayerKeys() {
        for device in [DeviceClass.phone, .compactPad, .pad, .largePad] {
            for layer in [KeyboardLayer.letters, .numbers, .symbols] {
                let keys = Layouts.layout(for: LayoutContext(device: device, layer: layer)).keys
                #expect(keys.contains { $0.action == .delete }, "\(device) \(layer)")
                #expect(keys.contains { $0.action == .space }, "\(device) \(layer)")
                #expect(keys.contains { if case .layer = $0.action { true } else { false } }, "\(device) \(layer)")
            }
        }
    }

    @Test func padKeysCarryFlickSecondaries() {
        let layout = Layouts.layout(for: LayoutContext(device: .pad, layer: .letters))
        let q = layout.keys.first { $0.action == .character("q") }
        #expect(q?.secondary == "1")
        #expect(q?.text(shifted: true) == "q")
        #expect(q?.text(shifted: false, flicked: true) == "1")
        let comma = layout.keys.first { $0.action == .character(",") }
        #expect(comma?.text(shifted: true) == "!")
    }

    @Test func alternatesIncludeTheBaseLetter() {
        let e = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters)).keys.first {
            $0.action == .character("e")
        }
        #expect(e?.alternates.contains("e") == true)
        #expect(e?.alternates.contains("é") == true)
    }

    @Test func landscapePhoneUsesNarrowerBottomKeys() {
        let portrait = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters))
        let landscape = Layouts.layout(for: LayoutContext(device: .phone, layer: .letters, isLandscape: true))
        #expect(portrait.keys.first { $0.action == .return }?.width == .pitch(2.5))
        #expect(landscape.keys.first { $0.action == .return }?.width == .pitch(2))
    }

    @Test func bottomRowKeys123AsWideAsEmoji() {
        for isLandscape in [false, true] {
            let keys = Layouts.layout(
                for: LayoutContext(
                    device: .phone, layer: .letters, showsGlobe: true, isLandscape: isLandscape, showsEmoji: true)
            ).keys
            let width = { (action: KeyAction) in keys.first { $0.action == action }?.width.span ?? 0 }
            #expect(width(.emoji) == (isLandscape ? 1 : 1.25), "the emoji key keeps its width")
            #expect(width(.layer(.numbers)) == width(.emoji), "123 is as wide as the emoji key")
            #expect(width(.return) == 1.4, "return is Raycast's")
        }
    }

    @Test func rowsFitTheirColumns() {
        let columns: [DeviceClass: Double] = [.phone: 10, .compactPad: 11.2, .pad: 12.5, .largePad: 14.54]
        for (device, total) in columns {
            for layer in [KeyboardLayer.letters, .numbers, .symbols] {
                for row in Layouts.layout(for: LayoutContext(device: device, layer: layer, showsGlobe: true)).rows {
                    let fixed = row.compactMap(\.width.span).reduce(0, +)
                    #expect(fixed <= total + 0.01, "\(device) \(layer) row overflows: \(fixed)")
                }
            }
        }
    }

    /// docs/design.md, "iPad": undo on the numbers and redo on the symbols where Apple's sit, and on the mini the three
    /// right keys of the bottom row in the room of the letters' two, so space doesn't move.
    @Test func iPadUndoAndRedoSitWhereApplesDo() {
        let screens: [(DeviceClass, Size, undo: (row: Int, key: Int), redo: (row: Int, key: Int))] = [
            (.compactPad, Size(width: 744, height: 1133), (3, 3), (3, 3)),
            (.pad, Size(width: 834, height: 1210), (1, 0), (1, 0)),
            (.largePad, Size(width: 1032, height: 1376), (2, 0), (3, 0)),
        ]
        for (device, screen, undo, redo) in screens {
            func grid(_ layer: KeyboardLayer) -> KeyGrid {
                KeyboardGeometry(
                    LayoutContext(device: device, layer: layer, showsGlobe: true), screen: screen, style: .ios26
                ).grid
            }
            #expect(grid(.numbers).rows[undo.row][undo.key].key.action == .undo, "\(device)")
            let symbols = device == .largePad ? grid(.numbers) : grid(.symbols)
            #expect(symbols.rows[redo.row][redo.key].key.action == .redo, "\(device)")
            let space = { (grid: KeyGrid) in grid.rows.last?.first { $0.key.action == .space }?.frame }
            #expect(space(grid(.numbers)) == space(grid(.letters)), "\(device)")
        }
    }

    /// docs/design.md, "iPad": Apple's keys measured on each iPad, sideways as well as upright.
    @Test func iPadKeysAreApplesSidewaysToo() {
        let screens: [(DeviceClass, Size, letter: Double, height: Double, bottom: Double)] = [
            (.compactPad, Size(width: 744, height: 1133), 54.45, 55.5, 8),
            (.compactPad, Size(width: 1133, height: 744), 87.16, 74.75, 10),
            (.pad, Size(width: 834, height: 1210), 56, 55.5, 8),
            (.pad, Size(width: 1210, height: 834), 81.52, 73.75, 11),
            (.largePad, Size(width: 1032, height: 1376), 64, 61, 4),
            (.largePad, Size(width: 1376, height: 1032), 84.6, 79, 4),
        ]
        for (device, screen, letter, height, bottom) in screens {
            let context = LayoutContext(
                device: device, layer: .letters, showsGlobe: true, isLandscape: screen.width > screen.height)
            let keys = KeyboardGeometry(context, screen: screen, style: .ios26)
            let q = keys.grid.frame(of: "q")
            #expect(abs((q?.width ?? 0) - letter) < 0.1, "\(device) \(screen): q is \(q?.width ?? 0) wide")
            #expect(q?.height == height && keys.metrics.bottomInset == bottom, "\(device) \(screen)")
        }
    }

    /// Apple's iOS 27 rows on each iPhone in portrait (iOS 27.2 simulator, Nov 16): how far above the bottom of the area
    /// iOS gives a third-party keyboard the first row's top sits, and how tall the last row is in that area.
    @Test func iOS27RowsSitWhereApplesDo() {
        let screens = [
            (Size(width: 390, height: 844), 201.0, 39.0), (Size(width: 402, height: 874), 201, 39),
            (Size(width: 420, height: 912), 220, 45), (Size(width: 440, height: 956), 220, 45),
            (Size(width: 375, height: 812), 210.25, 41.5), (Size(width: 375, height: 667), 208, 42),
        ]
        for (screen, firstRow, lastRow) in screens {
            let keys = KeyboardGeometry(LayoutContext(device: .phone, layer: .letters), screen: screen, style: .ios27)
            let grid = keys.grid
            #expect(abs(keys.height - grid.rows[0][0].frame.y - firstRow) < 0.01, "\(screen)")
            #expect(abs(grid.rows[3][0].frame.height - lastRow) < 0.01, "\(screen)")
        }
    }

    /// Apple's landscape keys on the iPhone 13 mini and the iPhone SE (iOS 27.2 simulator, Nov 16).
    @Test func landscapeKeysAreApplesOnTheMiniAndTheSE() {
        let context = LayoutContext(device: .phone, layer: .letters, showsGlobe: true, isLandscape: true)
        let mini = KeyboardGeometry(context, screen: Size(width: 812, height: 375), style: .ios27).grid
        #expect(mini.frame(of: "q")?.height == 34 && mini.frame(of: "a").map { $0.y - mini.frame(of: "q")!.y } == 41.67)
        let se = KeyboardGeometry(context, screen: Size(width: 667, height: 375), style: .ios27)
        #expect(se.grid.frame(of: "q")?.x == 72 && se.metrics.bottomInset == 4)
    }

    /// docs/design.md, "Per device": the bar over the keys, or a panel in its place.
    @Test func theToolbarFollowsTheDesignOnEachScreen() {
        let cover = KeyboardMetrics.for(.phone, width: 466, height: 678)
        #expect(
            cover.toolbar.height + cover.topInset == 3 + 38 + 7,
            "the mic's 38 with 7 above (4 of it iOS's backdrop) and 7 below: Apple's height, with the tools beside the suggestions"
        )
        #expect(
            cover.toolbar.panelHeight - cover.toolbar.height == 144, "a panel's results and search row replace the bar")
        #expect(!cover.toolbar.isCompact)
        #expect(cover.cornerRadius == 9 && cover.margin == .none)
        let open = KeyboardMetrics.for(.phone, width: 669, height: 951)
        #expect(open.margin == .none && open.toolbar == cover.toolbar)
        let side = KeyboardMetrics.for(.phone, width: 951, height: 669)
        #expect(side.toolbar.isCompact && side.margin == .none && side.toolbar.bar == cover.toolbar.bar)
        let folded = KeyboardMetrics.for(.phone, width: 678, height: 466)
        #expect(
            folded.toolbar.isCompact && folded.toolbar.bar == 32 && folded.toolbar.button == 24 && folded.topInset == 7)
        let landscape = KeyboardMetrics.for(.phone, width: 874, height: 402)
        #expect(landscape.toolbar.isCompact && landscape.margin == .none && landscape.topInset == 7)
        #expect(KeyboardMetrics.for(.pad, width: 834, height: 1194).toolbar.isCompact)
    }

    @Test func compactEmojiAndGifsAreOneRowOnEveryScreen() {
        let cover = KeyboardMetrics.for(.phone, width: 466, height: 678).toolbar
        let landscape = KeyboardMetrics.for(.phone, width: 951, height: 669).toolbar
        #expect(cover.showing(.emoji, compact: false) == cover, "the large panels are the default")
        for panel in [Panel.emoji, .gif] {
            let compact = cover.showing(panel, compact: true)
            #expect(compact.isCompact && compact.results == landscape.results && compact.field == landscape.field)
            #expect(compact.height == cover.height, "the bar stays as it is")
            #expect(landscape.showing(panel, compact: true) == landscape)
        }
        #expect(cover.showing(.clipboard, compact: true) == cover, "the clipboard keeps its rows")
        #expect(cover.showing(nil, compact: true) == cover)
    }

    /// His Duo open in portrait, slightly folded: iOS gave the keyboard about 322 of the 420 the GIF panel asked for.
    @Test func aPanelFitsTheRoomIOSGives() {
        let open = KeyboardMetrics.for(.phone, width: 669, height: 951)
        let toolbar = open.toolbar
        let keys = open.height(rows: 4, shortRows: 0)
        #expect(toolbar.fitting(toolbar.panelHeight) == toolbar, "a panel that fits keeps its size")
        let given = ((keys + toolbar.panelHeight) * 3).rounded(.down) / 3 - keys
        #expect(toolbar.fitting(given) == toolbar, "the height iOS rounds to the screen's pixels still fits")
        let folded = toolbar.fitting(322 - keys)
        #expect(
            folded.isCompact && folded.panelHeight <= 322 - keys && folded.results > 40, "one row, still a full one")
        #expect(folded.height == toolbar.height, "the bar stays as it is")
        #expect(toolbar.fitting(0).results == 0)
    }

    /// His Duo open in portrait, slightly folded: iOS gave Apple's keyboard and iikb the same height, about 50pt more than
    /// iikb asked for flat (his photos, Nov 3 1:51am and 1:53am), and Apple's rows took it.
    @Test func theKeysFillTheExtraHeightIOSGives() {
        let open = KeyboardMetrics.for(.phone, width: 669, height: 951)
        let keys = open.height(rows: 4, shortRows: 0)
        let tall = open.filling(keys + 50, rows: 4, shortRows: 0)
        #expect(tall.height(rows: 4, shortRows: 0) == keys + 50)
        #expect(tall.keyHeight == open.keyHeight + 12.5)
        #expect(tall.rowGap == open.rowGap && tall.topInset == open.topInset && tall.bottomInset == open.bottomInset)
        #expect(open.filling(keys, rows: 4, shortRows: 0) == open)
        #expect(
            open.filling(keys - 100, rows: 4, shortRows: 0) == open,
            "short of room, the panel gives way, not the keys")
        let numbers = open.filling(open.height(rows: 5, shortRows: 1) + 50, rows: 5, shortRows: 1)
        #expect(numbers.height(rows: 5, shortRows: 1) == open.height(rows: 5, shortRows: 1) + 50)
    }

    /// docs/design.md, "Per device": Apple's keys and letters on each of the Duo's screens, measured in the iOS 27.1
    /// simulator: (key height, row gap, key gap, side inset, letter size). Open, the keys take over Apple's margins and
    /// gaps, in the same height, as Bassim asked.
    @Test func theDuoMatchesApplesKeysOnEachScreen() {
        let screens: [(width: Double, height: Double, keys: [Double])] = [
            (466, 678, [45, 11, 6, 6.5, 25.5]),
            (669, 951, [49.42, 9, 6, 4.5, 28]),
            (678, 466, [33.33, 9, 7, 4.5, 23.5]),
            (951, 669, [41.67, 9, 6, 4.5, 28.5]),
        ]
        for screen in screens {
            let metrics = KeyboardMetrics.for(.phone, width: screen.width, height: screen.height)
            #expect(
                [metrics.keyHeight, metrics.rowGap, metrics.keyGap, metrics.sideInset, metrics.letterSize]
                    == screen.keys, "\(screen.width) × \(screen.height)")
        }
        let apple = [(Duo.Screen.openPortrait, 45.67, 14.0), (.openLandscape, 38.67, 13)]
        for (screen, key, row) in apple {
            let metrics = KeyboardMetrics.for(.phone, width: screen.size.width, height: screen.size.height)
            #expect(
                abs(
                    metrics.height(rows: 4, shortRows: 0)
                        - (metrics.topInset + 4 * key + 3 * row + metrics.bottomInset)) < 0.05,
                "\(screen.name): Apple's keyboard height")
        }
        #expect(
            KeyboardMetrics.for(.phone, width: 440, height: 956).letterSize == 23, "regular iPhones keep their letters")
    }

    /// The Duo's keys span the keyboard's whole width on its four screens.
    @Test func theDuosKeysSpanTheWholeWidth() {
        for screen in Duo.Screen.allCases {
            let (width, height) = (screen.size.width, screen.size.height)
            let context = LayoutContext(device: .phone, layer: .letters, showsGlobe: true, isLandscape: width > height)
            let metrics = KeyboardMetrics.for(.phone, width: width, height: height)
            let grid = KeyGrid(Layouts.layout(for: context), width: width, metrics: metrics.grid)
            let frames = grid.rows.flatMap { $0.map(\.frame) }
            let inset = metrics.sideInset + 0.01
            #expect(
                frames.map(\.x).min()! <= inset && frames.map { $0.x + $0.width }.max()! >= width - inset,
                "\(width) × \(height)")
            #expect(grid.expander == nil)
        }
    }
}
