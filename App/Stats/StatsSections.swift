import Charts
import KeyboardUI
import SwiftUI

/// One device's typing or talking, in its color: how fast, large, with how lately compares, then words or speed a day,
/// the hours you do it in, how fast you type, and what only that device knows: where your typed words came from and the
/// apps typed in on the iPhone, your dictations, or the apps you dictate into on the Mac; then the past year. Wide, the
/// speed, the history and the hours take the first pane and the rest the second.
struct DeviceStats: View {
    let kind: Activity.Kind
    let activity: Activity
    let device: StatsPage.Device
    @Environment(\.arrangement) private var arrangement

    var body: some View {
        if activity.isEmpty(kind) {
            empty
        } else if arrangement == .side {
            Panes {
                Column(top: 4) {
                    Speed(kind: kind, activity: activity, device: device)
                    History(activity: activity, kinds: [kind])
                    Rhythm(activity: activity, kinds: [kind])
                }
            } second: {
                Column(top: 4) { details(rhythm: false) }
            }
        } else {
            Column(top: 4) {
                Speed(kind: kind, activity: activity, device: device)
                History(activity: activity, kinds: [kind])
                details(rhythm: true)
            }
        }
    }

    @ViewBuilder private func details(rhythm: Bool) -> some View {
        if rhythm { Rhythm(activity: activity, kinds: [kind]) }
        if kind == .typed, !activity.speeds.isEmpty { Speeds(speeds: activity.speeds) }
        if device == .iPhone, kind == .typed { WordSources(channel: activity.total(.typed)) }
        if device == .iPhone, kind == .said { Dictations() }
        if let apps = activity.apps[kind], !apps.isEmpty { Apps(kind: kind, apps: apps) }
        Year(activity: activity, kinds: [kind])
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(
                kind == .typed ? "No Typing Yet" : "No Dictation Yet",
                systemImage: kind == .typed ? "keyboard" : "waveform")
        } description: {
            Text(emptyText)
        } actions: {
            if device == .iPhone, kind == .typed, !AppStatus.shared.fullAccess {
                Button("Allow Full Access") { AppStatus.openSettings() }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
        }
    }

    private var emptyText: String {
        switch (device, kind) {
        case (.iPhone, .typed):
            AppStatus.shared.fullAccess
                ? "Type with the keyboard anywhere. Your typing shows up here each time it closes."
                : "Type with the keyboard anywhere. Your typing shows up here each time it closes, once Allow Full Access is on."
        case (.iPhone, .said): "Tap the mic at the right end of the keyboard’s suggestions and talk."
        case (.computer(let name), .typed): "Keystroke hasn’t counted any typing on \(name) yet."
        case (.computer(let name), .said): "Keystroke hasn’t counted any dictation on \(name) yet."
        }
    }
}

extension Activity.Kind {
    fileprivate var noun: String { self == .typed ? "typed" : "said" }
}

extension Date {
    fileprivate var day: Date { Calendar.current.startOfDay(for: self) }

    fileprivate func days(_ count: Int) -> Date { Calendar.current.date(byAdding: .day, value: count, to: day) ?? self }
}

/// How fast you type or talk, large, with a chip for how the last week compares, then how much and for how long.
private struct Speed: View {
    let kind: Activity.Kind
    let activity: Activity
    let device: StatsPage.Device

    private var all: Activity.Channel { activity.total(kind) }

    /// How many words a minute the last week is above or below all of it, once it's a whole one.
    private var trend: Int? {
        guard let speed = all.speed, let lately = activity.total(kind, since: Date.now.days(-6)).speed else {
            return nil
        }
        let change = Int((lately - speed).rounded())
        return change == 0 ? nil : change
    }

    private var fastest: (date: Date, speed: Double)? {
        activity.days.compactMap { date, day in
            let channel = kind == .typed ? day.typed : day.said
            return channel.seconds >= 120 ? channel.speed.map { (date, $0) } : nil
        }.max { $0.speed < $1.speed }
    }

    var body: some View {
        StatCard(
            symbol: kind == .typed ? "speedometer" : "waveform", color: kind.color,
            title: kind == .typed ? "Typing speed" : "Talking speed"
        ) {
            LeadNumber(value: all.speed.map { "\(Int($0.rounded())) wpm" } ?? "–", size: 52) {
                if let trend { TrendChip(points: trend) }
            }
            Text(caption)
                .font(.footnote)
                .foregroundStyle(Color.appSecondary)
                .lineLimit(3, reservesSpace: true)
            Rectangle().fill(Color.appDivider).frame(height: 1)
            Figures {
                Figure(value: all.words.formatted(), label: all.words == 1 ? "word \(kind.noun)" : "words \(kind.noun)")
                Figure(value: Self.time(all.seconds), label: kind == .typed ? "typing" : "talking")
                if kind == .said, all.dictations > 0 {
                    Figure(value: all.dictations.formatted(), label: all.dictations == 1 ? "dictation" : "dictations")
                } else {
                    let today = activity.channel(kind, on: Date.now.day).words
                    Figure(value: today.formatted(), label: "today")
                }
            }
            if let footer { Caption(footer) }
        }
    }

    private var caption: String {
        var lines = [
            kind == .typed
                ? "Words of five letters a minute while you type, pauses over 4 seconds left out."
                : device != .iPhone
                    ? "Words of five letters a minute, over the dictations Keystroke timed."
                    : "Words a minute while you talk."
        ]
        if kind == .said, let said = all.speed, let typed = activity.total(.typed).speed, typed > 0 {
            lines.append(String(format: "%.1f× as fast as you type.", said / typed))
        }
        if let fastest {
            lines.append(
                "Fastest day: \(Int(fastest.speed.rounded()))\u{00A0}wpm, \(fastest.date.formatted(.dateTime.month(.abbreviated).day()))."
            )
        }
        return lines.joined(separator: " ")
    }

    private var footer: String? {
        guard case .computer(let name) = device else { return nil }
        let asOf =
            Computers.shared.asOf[name].map {
                ", as of \($0.formatted(Calendar.current.isDateInToday($0) ? .dateTime.hour().minute() : .dateTime.month(.abbreviated).day().hour().minute()))"
            } ?? ""
        return "From Keystroke on \(name)\(asOf)."
    }

    static func time(_ seconds: Double) -> String {
        seconds < 60
            ? "<1m"
            : Duration.seconds(seconds).formatted(
                .units(allowed: [.hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }
}

/// Where the iPhone's typed words came from: as you typed them, fixed by autocorrect, or picked from the bar; then how
/// often you took a fix back, the keys you deleted and the emoji you added.
private struct WordSources: View {
    let channel: Activity.Channel

    var body: some View {
        let words = max(channel.words, 1)
        let corrected = min(channel.corrected, words)
        let picked = min(channel.picked, words - corrected)
        let parts = [
            SegmentedBar.Part(
                name: "As typed", share: Double(words - corrected - picked) / Double(words), color: TapColor.aim),
            SegmentedBar.Part(name: "Autocorrected", share: Double(corrected) / Double(words), color: TapColor.miss),
            SegmentedBar.Part(
                name: "From the bar", share: Double(picked) / Double(words), color: Color.appSecondary.opacity(0.45)),
        ]
        StatCard(symbol: "character.cursor.ibeam", color: .blue, title: LabL10n.text("Your typed words")) {
            SegmentedBar(parts: parts)
            Rectangle().fill(Color.appDivider).frame(height: 1)
            Figures {
                Figure(
                    value: channel.corrected > 0 ? share(channel.undone, of: channel.corrected) : "–",
                    label: "taken back")
                Figure(value: channel.keys > 0 ? share(channel.deletes, of: channel.keys) : "–", label: "deleted")
                Figure(value: channel.emoji.formatted(), label: "emoji")
            }
            Caption("Taken back: autocorrect fixes you undid. Deleted: taps on delete.")
        }
    }

    private func share(_ part: Int, of whole: Int) -> String {
        (Double(part) / Double(whole)).formatted(.percent.precision(.fractionLength(0)))
    }
}

/// One whole split into parts, each its own block with its share on it where it fits, and their names under it.
struct SegmentedBar: View {
    struct Part {
        let name: String
        let share: Double
        let color: Color
    }

    let parts: [Part]

    private var shown: [Part] { parts.filter { $0.share >= 0.005 } }

    private var legend: some View {
        ForEach(shown.indices, id: \.self) { index in
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(shown[index].color).frame(width: 8, height: 8)
                Text("\(shown[index].name) \(TapMapPalette.percent(shown[index].share))")
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let gap: CGFloat = 2
                let width = proxy.size.width - gap * CGFloat(shown.count - 1)
                HStack(spacing: gap) {
                    ForEach(shown.indices, id: \.self) { index in
                        let part = shown[index]
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(part.color)
                            .frame(width: max(width * part.share, 3))
                            .overlay(alignment: .leading) {
                                if width * part.share >= 48 {
                                    Text(TapMapPalette.percent(part.share))
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.leading, 8)
                                }
                            }
                    }
                }
            }
            .frame(height: 28)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { legend }
                VStack(alignment: .leading, spacing: 4) { legend }
            }
            .font(.footnote)
            .foregroundStyle(Color.appSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown.map { "\($0.name) \(TapMapPalette.percent($0.share))" }.joined(separator: ", "))
    }
}

/// The apps your words went into, most first, each with a bar of its share; past the fifth, the rest as one.
private struct Apps: View {
    let kind: Activity.Kind
    let apps: [(name: String, words: Int)]

    private var rows: [(name: String, words: Int)] {
        guard apps.count > 6 else { return apps }
        return Array(apps.prefix(5)) + [("Other apps", apps.dropFirst(5).reduce(0) { $0 + $1.words })]
    }

    var body: some View {
        let top = Double(max(rows.map(\.words).max() ?? 1, 1))
        StatCard(
            symbol: "square.grid.2x2.fill", color: .purple,
            title: kind == .typed ? "Where you type" : "Where you dictate"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(rows, id: \.name) { app in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text(app.words.formatted())
                                .monospacedDigit()
                                .foregroundStyle(Color.appSecondary)
                        }
                        GeometryReader { proxy in
                            Capsule()
                                .fill(kind.color.gradient)
                                .frame(width: max(proxy.size.width * Double(app.words) / top, 4))
                        }
                        .frame(height: 6)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(app.name), \(app.words.formatted()) words")
                }
            }
        }
    }
}

/// The iPhone's dictations: how long they run, how many weren't typed, and the model that wrote most.
private struct Dictations: View {
    var body: some View {
        let all = Transcripts.shared.all.filter { !$0.text.isEmpty }
        let lengths = all.map(\.seconds).sorted()
        let models = Dictionary(grouping: all.compactMap(\.model), by: \.self).max { $0.value.count < $1.value.count }?
            .key
        if !lengths.isEmpty {
            StatCard(symbol: "text.bubble.fill", color: .pink, title: LabL10n.text("Your dictations")) {
                StatGrid {
                    Stat(label: "Typical length", value: Self.length(lengths[lengths.count / 2]))
                    Stat(label: "Longest", value: Self.length(lengths.last ?? 0))
                    Stat(label: "Not typed", value: all.count(where: { !$0.typed }).formatted())
                    if let models { Stat(label: "Written most by", value: models) }
                }
            }
        }
    }

    private static func length(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
