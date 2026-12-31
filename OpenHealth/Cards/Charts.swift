import Charts
import SwiftUI

/// Live charts are colored; sample charts on the permission screen are gray and dashed.
enum ChartStyle {
    case live
    case sample
}

/// Fixed shapes for the gray sample charts. Not the person's data.
enum SampleData {
    static let today = MockData.today
    static var heartMonth: [DailyValue] { MockData.heartThisMonth(today: today) }
    /// Bar and line shapes taken from the design's sample card.
    static var sleepWeek: [DailyValue] { week([450, 420, 465, 435, 405, 455, 440]) }
    static var heartWeek: [DailyValue] { week([57, 58, 56, 57, 58, 56, 56.5]) }

    private static func week(_ values: [Double]) -> [DailyValue] {
        values.enumerated().map { index, value in
            DailyValue(date: AppCalendar.calendar.date(byAdding: .day, value: index - 7, to: today)!, value: value)
        }
    }
}

// MARK: - Resting heart rate line

struct HeartLineChart: View {
    let values: [DailyValue]
    var style: ChartStyle = .live
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Loose bounds keep the line gentle, as in the design.
    private var lower: Double { (values.map(\.value).min() ?? 50) - 9 }
    private var upper: Double { (values.map(\.value).max() ?? 70) + 5 }

    /// Dec 1, 8, 15, 22 — every 7 days from the first value.
    private var axisDates: [Date] {
        guard let first = values.first?.date, let last = values.last?.date else { return [] }
        // Fewer labels at accessibility text sizes so none are cut off.
        let step = dynamicTypeSize.isAccessibilitySize ? 14 : 7
        return stride(from: 0, to: 31, by: step).compactMap {
            AppCalendar.calendar.date(byAdding: .day, value: $0, to: first)
        }.filter { $0 <= last }
    }

    var body: some View {
        Chart {
            ForEach(values) { value in
                AreaMark(
                    x: .value("Day", value.date, unit: .day),
                    yStart: .value("Base", lower),
                    yEnd: .value("Beats per minute", value.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(areaStyle)

                LineMark(x: .value("Day", value.date, unit: .day), y: .value("Beats per minute", value.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(style == .live ? Theme.Colors.heartChart : Theme.Colors.sampleLine)
                    .lineStyle(lineStyle)
            }
            if style == .live, let last = values.last {
                PointMark(x: .value("Day", last.date, unit: .day), y: .value("Beats per minute", last.value))
                    .foregroundStyle(Theme.Colors.heartChart)
                    .symbolSize(64)
            }
        }
        .chartYScale(domain: lower...upper)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: axisDates) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .topLeading)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
        }
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }

    private var areaStyle: AnyShapeStyle {
        switch style {
        case .live:
            AnyShapeStyle(LinearGradient(
                colors: [Theme.Colors.heartChart.opacity(0.18), Theme.Colors.heartChart.opacity(0)],
                startPoint: .top, endPoint: .bottom
            ))
        case .sample:
            AnyShapeStyle(Theme.Colors.sampleFill)
        }
    }

    private var lineStyle: StrokeStyle {
        style == .live
            ? StrokeStyle(lineWidth: 2.5, lineCap: .round)
            : StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 5])
    }
}

// MARK: - Sleep bars

/// Plain bars for the small Summary card.
struct SleepBarsMini: View {
    let values: [DailyValue]

    var body: some View {
        Chart(values) { value in
            BarMark(x: .value("Night", value.date, unit: .day), y: .value("Minutes", value.value))
                .foregroundStyle(Theme.Colors.sleepChart)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        // Starts above zero so short and long nights look as different as in the design.
        .chartYScale(domain: 270...460)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartPlotStyle { $0.clipped() }
        .accessibilityHidden(true)
    }
}

/// Bars with weekday labels, with an optional heart rate line above them.
struct SleepWeekChart: View {
    let sleep: [DailyValue]
    var heart: [DailyValue] = []
    var style: ChartStyle = .live

    private static let weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)

    /// Bars use 0…0.78 of the height, the heart line 0.86…1, so the two scales don't clash.
    private func barHeight(_ minutes: Double) -> Double {
        0.15 + (minutes - 360) / (480 - 360) * 0.6
    }

    private func lineHeight(_ bpm: Double) -> Double {
        let values = heart.map(\.value)
        guard let low = values.min(), let high = values.max(), high > low else { return 0.92 }
        return 0.86 + (bpm - low) / (high - low) * 0.12
    }

    private func label(_ date: Date) -> String { date.formatted(Self.weekday) }

    var body: some View {
        Chart {
            ForEach(sleep) { night in
                BarMark(x: .value("Night", label(night.date)), y: .value("Sleep", barHeight(night.value)), width: .ratio(0.56))
                    .foregroundStyle(style == .live ? Theme.Colors.sleepChart : Theme.Colors.sampleBar)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            ForEach(heart) { day in
                LineMark(x: .value("Night", label(day.date)), y: .value("Heart", lineHeight(day.value)))
                    .foregroundStyle(style == .live ? Theme.Colors.heartChart : Theme.Colors.sampleLine)
                    .lineStyle(style == .live
                        ? StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        : StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 5]))
            }
        }
        .chartYScale(domain: 0...1)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { _ in
                AxisValueLabel(centered: true)
                    .font(Theme.Fonts.card)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Steps ring

struct StepsRing: View {
    let progress: Double
    var style: ChartStyle = .live
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle()
                .stroke(style == .live ? Theme.Colors.stepsTrack : Theme.Colors.sampleFill, lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(
                    style == .live ? Theme.Colors.stepsRing : Theme.Colors.sampleLine,
                    style: style == .live
                        ? StrokeStyle(lineWidth: 9, lineCap: .round)
                        : StrokeStyle(lineWidth: 4, lineCap: .round, dash: [6, 5])
                )
                .rotationEffect(.degrees(-90))
        }
        .padding(4.5)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#Preview("Charts") {
    VStack(spacing: 16) {
        HeartLineChart(values: SampleData.heartMonth).frame(height: 120)
        HeartLineChart(values: SampleData.heartMonth, style: .sample).frame(height: 120)
        SleepBarsMini(values: SampleData.sleepWeek).frame(width: 150, height: 64)
        SleepWeekChart(sleep: SampleData.sleepWeek, style: .sample).frame(height: 120)
        SleepWeekChart(sleep: SampleData.sleepWeek, heart: SampleData.heartWeek, style: .sample).frame(height: 120)
        HStack { StepsRing(progress: 0.84); StepsRing(progress: 0.84, style: .sample) }
    }
    .padding()
}
