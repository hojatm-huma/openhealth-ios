import SwiftUI

/// Screens 4, 8 and 8b: a gray sample of the widget and the Health types it still needs.
struct PermissionView: View {
    let request: String
    let kind: WidgetKind
    /// Only types never asked for before.
    let types: [HealthType]
    let onEdit: () -> Void
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    StepIconTile(icon: .ready)
                        .padding(.bottom, 4)
                    Text("Here's your widget")
                        .font(Theme.Fonts.stepTitle)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    requestRow
                        .padding(.top, 2)
                }
                .padding(.top, 8)
                SampleCard(kind: kind)
                needsCard
            }
            .padding(.horizontal, Theme.Metrics.sideMargin)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Continue", action: onContinue)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Theme.Metrics.sideMargin)
                .padding(.bottom, 8)
                .background(Theme.Colors.background)
        }
    }

    /// The pencil box returns to 2b with the text kept.
    private var requestRow: some View {
        Button(action: onEdit) {
            HStack(spacing: 10) {
                Text(request)
                    .font(Theme.Fonts.card)
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "pencil")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.Colors.accent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit request: \(request)")
    }

    private var needsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This widget needs")
                .font(Theme.Fonts.card.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(Array(types.enumerated()), id: \.element) { index, type in
                    HealthTypeRow(type: type, showsDivider: index > 0)
                }
            }
            Text(types.count > 1
                 ? "Open Health reads both from Health to draw the widget. They stay on this iPhone. iOS asks you to confirm next."
                 : "Open Health reads it from Health to draw the widget. It stays on this iPhone. iOS asks you to confirm next.")
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

private struct HealthTypeRow: View {
    let type: HealthType
    let showsDivider: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(tint, in: Circle())
                .accessibilityHidden(true)
            Text(type.title)
                .font(Theme.Fonts.card)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .overlay(alignment: .top) {
                    if showsDivider { Rectangle().fill(Theme.Colors.separator).frame(height: 1) }
                }
        }
    }

    private var symbol: String {
        switch type {
        case .restingHeartRate: "heart.fill"
        case .sleep: "moon.fill"
        case .steps: "bolt.fill"
        }
    }

    private var color: Color {
        switch type {
        case .restingHeartRate: Theme.Colors.heartChart
        case .sleep: Theme.Colors.sleepChart
        case .steps: Theme.Colors.stepsRing
        }
    }

    private var tint: Color {
        switch type {
        case .restingHeartRate: Theme.Colors.heartTint
        case .sleep: Theme.Colors.sleepTint
        case .steps: Theme.Colors.stepsTint
        }
    }
}

/// The widget drawn in gray with a "SAMPLE" tag. Not the person's data.
struct SampleCard: View {
    let kind: WidgetKind

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(kind: kind, style: .sample) { SampleTag() }
            chart
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Metrics.cardHeight - 2 * Theme.Metrics.cardPadding, alignment: .topLeading)
        .cardStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var chart: some View {
        switch kind {
        case .heartLine:
            HeartLineChart(values: SampleData.heartMonth, style: .sample).frame(height: 116)
        case .sleepBars:
            SleepWeekChart(sleep: SampleData.sleepWeek, style: .sample).frame(height: 116)
        case .sleepAndHeart:
            SleepWeekChart(sleep: SampleData.sleepWeek, heart: SampleData.heartWeek, style: .sample).frame(height: 116)
        case .stepsRing:
            StepsRing(progress: 0.84, style: .sample, size: 80)
                .frame(maxWidth: .infinity, minHeight: 116)
        }
    }

    private var accessibilityText: String {
        switch kind {
        case .heartLine: "Sample chart of resting heart rate through the month, not your data"
        case .sleepBars: "Sample chart of nightly sleep this week, not your data"
        case .sleepAndHeart: "Sample chart of nightly sleep as bars with resting heart rate as a line, not your data"
        case .stepsRing: "Sample ring of steps today against your goal, not your data"
        }
    }
}

#Preview("4 Permission") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.permission(kind: .heartLine, types: [.restingHeartRate])))
    }
    .environment(AppModel.preview())
}

#Preview("8 Permission, later widget") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(
            .permission(kind: .sleepBars, types: [.sleep]),
            text: "Chart how long I slept each night this week"
        ))
    }
    .environment(AppModel.preview())
}

#Preview("8b Permission, two types") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(
            .permission(kind: .sleepAndHeart, types: [.sleep, .restingHeartRate]),
            text: "Compare my sleep with my resting heart rate this week"
        ))
    }
    .environment(AppModel.preview())
}

#Preview("Permission, steps") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.permission(kind: .stepsRing, types: [.steps]), text: "Show my steps today against my goal"))
    }
    .environment(AppModel.preview())
}
