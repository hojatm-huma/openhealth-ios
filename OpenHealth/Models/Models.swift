import Foundation

/// A kind of data Apple Health stores that a widget can read.
enum HealthType: String, CaseIterable, Hashable, Sendable {
    case restingHeartRate
    case sleep
    case steps

    /// Name used in "This widget needs".
    var title: String {
        switch self {
        case .restingHeartRate: "Resting heart rate"
        case .sleep: "Sleep"
        case .steps: "Steps"
        }
    }
}

/// What the AI decided to draw for a request.
enum WidgetKind: String, CaseIterable, Hashable, Sendable {
    /// Resting heart rate line, this month.
    case heartLine
    /// Sleep bars, last 7 nights.
    case sleepBars
    /// Steps ring against the goal.
    case stepsRing
    /// Sleep bars with a resting heart rate line.
    case sleepAndHeart

    /// Health types the widget reads, in the order they're listed.
    var healthTypes: [HealthType] {
        switch self {
        case .heartLine: [.restingHeartRate]
        case .sleepBars: [.sleep]
        case .stepsRing: [.steps]
        case .sleepAndHeart: [.sleep, .restingHeartRate]
        }
    }

    /// Title on the Summary card.
    var title: String {
        switch self {
        case .heartLine: "Resting heart rate"
        case .sleepBars: "Sleep this week"
        case .stepsRing: "Steps today"
        case .sleepAndHeart: "Sleep and resting heart rate"
        }
    }

    /// Title on the gray sample card of the permission screen.
    var sampleTitle: String {
        switch self {
        case .sleepBars: "Sleep"
        default: title
        }
    }

    /// Wide cards always take a full row. Line charts need the width to read well.
    var isWide: Bool {
        switch self {
        case .heartLine, .sleepAndHeart: true
        case .sleepBars, .stepsRing: false
        }
    }
}

/// One value for one day.
struct DailyValue: Hashable, Sendable, Identifiable {
    var date: Date
    var value: Double
    var id: Date { date }
}

/// What a widget shows once it has read Health.
enum WidgetData: Hashable, Sendable {
    /// Resting heart rate in bpm per day.
    case heart([DailyValue])
    /// Minutes asleep per night.
    case sleep([DailyValue])
    case steps(count: Int, goal: Int)
    /// Either part can be empty when Health returned nothing for it.
    case sleepAndHeart(sleep: [DailyValue], heart: [DailyValue])

    /// True when Health gave nothing to draw.
    var isEmpty: Bool {
        switch self {
        case .heart(let values), .sleep(let values): values.isEmpty
        case .steps(let count, _): count == 0
        case .sleepAndHeart(let sleep, let heart): sleep.isEmpty && heart.isEmpty
        }
    }
}

/// A card on Summary.
struct WidgetItem: Identifiable, Hashable, Sendable {
    enum State: Hashable, Sendable {
        case reading
        case loaded(WidgetData)
        case noData
    }

    let id: UUID
    var request: String
    var kind: WidgetKind
    var state: State

    init(id: UUID = UUID(), request: String, kind: WidgetKind, state: State = .reading) {
        self.id = id
        self.request = request
        self.kind = kind
        self.state = state
    }
}

/// The signed-in person. Apple shares the name only at the first sign-in.
struct Account: Hashable, Sendable {
    var name: String?

    var displayName: String { name ?? "Signed in" }
}

/// Why a request didn't make a widget. Shown at the top of the describe screen.
enum MakeWidgetError: Error, Hashable, Sendable {
    /// Apple Health doesn't record what was asked for (screen 3b).
    case unsupported(message: String)
    /// No connection (screen 3c).
    case offline

    var message: String {
        switch self {
        case .unsupported(let message): message
        case .offline: "Your request is kept. Try again when you're online."
        }
    }
}
