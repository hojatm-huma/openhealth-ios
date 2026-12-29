import SwiftUI

/// A Summary card in any state: reading, chart, or "No data yet".
struct WidgetCardView: View {
    let item: WidgetItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Metrics.cardHeight - 2 * Theme.Metrics.cardPadding,
               maxHeight: .infinity, alignment: .topLeading)
        .cardStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CardAccessibility.label(for: item))
    }

    @ViewBuilder private var content: some View {
        switch item.state {
        case .reading:
            CardHeader(kind: item.kind)
            VStack(spacing: 10) {
                Spinner()
                Text("Reading from Health…")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 12)
        case .noData:
            CardHeader(kind: item.kind)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                Text("No data yet")
                    .font(Theme.Fonts.card.weight(.semibold))
                Text("If you expected data here, check that Open Health can read it in Settings › Privacy & Security › Health.")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .loaded(let data):
            LoadedCardContent(kind: item.kind, data: data)
        }
    }
}

/// Icon and colored title, with optional text on the right.
struct CardHeader<Trailing: View>: View {
    let kind: WidgetKind
    var style: ChartStyle = .live
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(icons, id: \.symbol) { icon in
                    Image(systemName: icon.symbol)
                        .font(.caption2)
                        .foregroundStyle(icon.color)
                }
            }
            Text(style == .live ? kind.title : kind.sampleTitle)
                .font(Theme.Fonts.small.weight(.semibold))
                .foregroundStyle(titleColor)
            Spacer(minLength: 4)
            trailing
        }
    }

    private var icons: [(symbol: String, color: Color)] {
        switch kind {
        case .heartLine: [("heart.fill", Theme.Colors.heartTitle)]
        case .sleepBars: [("moon.fill", Theme.Colors.sleepChart)]
        case .stepsRing: [("bolt.fill", Theme.Colors.stepsTitle)]
        case .sleepAndHeart: [("moon.fill", Theme.Colors.sleepChart), ("heart.fill", Theme.Colors.heartTitle)]
        }
    }

    private var titleColor: Color {
        switch kind {
        case .heartLine: Theme.Colors.heartTitle
        case .sleepBars: Theme.Colors.sleepTitle
        case .stepsRing: Theme.Colors.stepsTitle
        case .sleepAndHeart: Theme.Colors.sampleTitle
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(kind: WidgetKind, style: ChartStyle = .live) {
        self.init(kind: kind, style: style) { EmptyView() }
    }
}

private struct LoadedCardContent: View {
    let kind: WidgetKind
    let data: WidgetData

    var body: some View {
        switch data {
        case .heart(let values):
            CardHeader(kind: kind) {
                if let latest = values.last {
                    (Text("Latest ").foregroundStyle(Theme.Colors.secondaryText)
                        + Text("\(Int(latest.value)) bpm").fontWeight(.semibold).foregroundStyle(.black))
                        .font(Theme.Fonts.small)
                }
            }
            HeartLineChart(values: values)
                .frame(minHeight: 100)
        case .sleep(let values):
            CardHeader(kind: kind)
            Spacer(minLength: 0)
            SleepBarsMini(values: values)
                .frame(height: 64)
            Spacer(minLength: 0)
            (Text("Average ").foregroundStyle(Theme.Colors.secondaryText)
                + Text(CardFormat.duration(minutes: CardFormat.average(values))).fontWeight(.semibold).foregroundStyle(.black))
                .font(Theme.Fonts.small)
        case .steps(let count, let goal):
            CardHeader(kind: kind)
            Spacer(minLength: 0)
            StepsRing(progress: Double(count) / Double(goal))
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            (Text(count.formatted()).fontWeight(.semibold).foregroundStyle(.black)
                + Text(" of \(goal.formatted())").foregroundStyle(Theme.Colors.secondaryText))
                .font(Theme.Fonts.small)
        case .sleepAndHeart(let sleep, let heart):
            CardHeader(kind: kind)
            SleepWeekChart(sleep: sleep, heart: heart)
                .frame(minHeight: 100)
        }
    }
}

// MARK: - Formatting and VoiceOver

enum CardFormat {
    static func average(_ values: [DailyValue]) -> Double {
        values.isEmpty ? 0 : values.map(\.value).reduce(0, +) / Double(values.count)
    }

    /// "7 h 10 min"
    static func duration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return "\(total / 60) h \(total % 60) min"
    }

    /// "7 hours 10 minutes", for VoiceOver.
    static func spokenDuration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let hours = total / 60, mins = total % 60
        return "\(hours) \(hours == 1 ? "hour" : "hours") \(mins) \(mins == 1 ? "minute" : "minutes")"
    }
}

enum CardAccessibility {
    /// One sentence per card, e.g. "Resting heart rate. Latest, 57 beats per minute. This month, between 54 and 61."
    static func label(for item: WidgetItem) -> String {
        let title = item.kind.title
        switch item.state {
        case .reading:
            return "\(title). Reading from Health."
        case .noData:
            return "\(title). No data yet. If you expected data here, check that Open Health can read it in Settings, Privacy & Security, Health."
        case .loaded(let data):
            return "\(title). " + describe(data)
        }
    }

    static func describe(_ data: WidgetData) -> String {
        switch data {
        case .heart(let values):
            return heartSentence(values, period: "This month")
        case .sleep(let values):
            return sleepSentence(values)
        case .steps(let count, let goal):
            let percent = Int((Double(count) / Double(goal) * 100).rounded())
            return "\(count.formatted()) of \(goal.formatted()) steps, \(percent) percent of goal."
        case .sleepAndHeart(let sleep, let heart):
            var parts: [String] = []
            parts.append(sleep.isEmpty ? "Sleep, no data yet." : sleepSentence(sleep))
            parts.append(heart.isEmpty ? "Resting heart rate, no data yet." : "Resting heart rate. " + heartSentence(heart, period: "This week"))
            return parts.joined(separator: " ")
        }
    }

    private static func heartSentence(_ values: [DailyValue], period: String) -> String {
        guard let latest = values.last else { return "No data yet." }
        let numbers = values.map(\.value)
        return "Latest, \(Int(latest.value)) beats per minute. \(period), between \(Int(numbers.min()!)) and \(Int(numbers.max()!))."
    }

    private static func sleepSentence(_ values: [DailyValue]) -> String {
        let numbers = values.map(\.value)
        guard let low = numbers.min(), let high = numbers.max() else { return "No data yet." }
        return "Average, \(CardFormat.spokenDuration(minutes: CardFormat.average(values))). "
            + "Shortest night \(CardFormat.spokenDuration(minutes: low)), longest \(CardFormat.spokenDuration(minutes: high))."
    }
}

// MARK: - Previews

#Preview("Cards") {
    let today = MockData.today
    ScrollView {
        VStack(spacing: 16) {
            WidgetCardView(item: WidgetItem(request: "", kind: .heartLine, state: .reading))
            WidgetCardView(item: WidgetItem(request: "", kind: .heartLine, state: .loaded(.heart(MockData.heartThisMonth(today: today)))))
            WidgetCardView(item: WidgetItem(request: "", kind: .heartLine, state: .noData))
            HStack(spacing: 16) {
                WidgetCardView(item: WidgetItem(request: "", kind: .sleepBars, state: .loaded(.sleep(MockData.sleepLastWeek(today: today)))))
                WidgetCardView(item: WidgetItem(request: "", kind: .stepsRing, state: .loaded(.steps(count: 8412, goal: 10000))))
            }
            .fixedSize(horizontal: false, vertical: true)
            WidgetCardView(item: WidgetItem(request: "", kind: .sleepAndHeart, state: .loaded(.sleepAndHeart(
                sleep: MockData.sleepLastWeek(today: today), heart: MockData.heartLastWeek(today: today)))))
        }
        .padding(16)
    }
    .background(Theme.Colors.background)
}
