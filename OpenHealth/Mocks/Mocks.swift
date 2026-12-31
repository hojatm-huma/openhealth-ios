import Foundation
import Observation

/// Fixed values so screens match the design pictures.
enum MockData {
    /// Sunday, December 27, 2026.
    static let today = AppCalendar.date(2026, 12, 27)
    static let name = "Alex Morgan"

    /// Resting heart rate, Dec 1–27 (bpm).
    static let restingHeartRate: [Double] = [
        57, 58, 58, 56, 60, 59, 58, 59, 61, 60, 58, 57, 58, 57,
        56, 54, 55, 56, 57, 56, 58, 59, 58, 57, 58, 58, 57,
    ]
    /// Sleep, Sun Dec 20 – Sat Dec 26 (minutes).
    static let sleepMinutes: [Double] = [410, 445, 385, 455, 430, 440, 445]
    static let steps = 8_412
    static let stepsGoal = 10_000

    /// Heart rate for each day of `today`'s month up to and including `today`.
    static func heartThisMonth(today: Date) -> [DailyValue] {
        let calendar = AppCalendar.calendar
        let day = calendar.component(.day, from: today)
        guard let start = calendar.date(byAdding: .day, value: 1 - day, to: today) else { return [] }
        return restingHeartRate.prefix(day).enumerated().map { index, value in
            DailyValue(date: calendar.date(byAdding: .day, value: index, to: start)!, value: value)
        }
    }

    /// Sleep for the 7 nights before `today`.
    static func sleepLastWeek(today: Date) -> [DailyValue] {
        let calendar = AppCalendar.calendar
        return sleepMinutes.enumerated().map { index, value in
            DailyValue(date: calendar.date(byAdding: .day, value: index - 7, to: today)!, value: value)
        }
    }

    /// Heart rate on the same 7 days as `sleepLastWeek`.
    static func heartLastWeek(today: Date) -> [DailyValue] {
        let month = heartThisMonth(today: today)
        let nights = Set(sleepLastWeek(today: today).map(\.date))
        return month.filter { nights.contains($0.date) }
    }
}

// MARK: - Sign-in

@MainActor
final class MockSignInService: SignInService {
    /// Apple shares the name only the first time. Later sign-ins return no name.
    private var hasSharedName = false
    var delay: Duration

    init(delay: Duration = .milliseconds(300)) {
        self.delay = delay
    }

    func restoreSession() async -> Account? { nil }

    func signIn() async throws -> Account {
        try? await Task.sleep(for: delay)
        defer { hasSharedName = true }
        return Account(name: hasSharedName ? nil : MockData.name)
    }

    func signOut() async {}

    func deleteAccount() async throws {
        hasSharedName = false
    }
}

// MARK: - Making a widget

@MainActor
final class MockWidgetMaker: WidgetMaker {
    /// When true every request fails as offline (screen 3c).
    var isOffline = false
    var delay: Duration

    init(delay: Duration = .seconds(2)) {
        self.delay = delay
    }

    func makeWidget(from request: String, today: Date) async throws(MakeWidgetError) -> WidgetKind {
        try? await Task.sleep(for: delay)
        if isOffline { throw .offline }
        return try Self.match(request)
    }

    /// The request table. Matched on words, ignoring case; the first match wins.
    nonisolated static func match(_ request: String) throws(MakeWidgetError) -> WidgetKind {
        let text = request.lowercased()
        if text.contains("screen time") {
            throw .unsupported(message: "Apple Health doesn't record screen time. Try an example below.")
        }
        if text.contains("compare") { return .sleepAndHeart }
        if text.contains("heart") { return .heartLine }
        if text.contains("slept") || text.contains("sleep") { return .sleepBars }
        if text.contains("steps") { return .stepsRing }
        throw .unsupported(message: "Apple Health may not record this. Try an example below.")
    }
}

// MARK: - Health

/// Stands in for HealthKit. Its permission sheet is a plain alert, shown by `mockHealthPrompt()`.
@MainActor
@Observable
final class MockHealthStore: HealthReader {
    /// Types the app has asked for, whatever the answer.
    private(set) var askedTypes: Set<HealthType> = []
    /// Types the person allowed. The app never sees this, as with HealthKit.
    private(set) var allowedTypes: Set<HealthType> = []
    /// The open permission prompt, if any.
    private(set) var pendingPrompt: [HealthType]?
    @ObservationIgnored private var promptContinuation: CheckedContinuation<Void, Never>?
    @ObservationIgnored var readDelay: Duration
    /// Tests answer prompts directly instead of through the alert.
    @ObservationIgnored var autoAnswer: Bool?

    init(readDelay: Duration = .seconds(2), autoAnswer: Bool? = nil) {
        self.readDelay = readDelay
        self.autoAnswer = autoAnswer
    }

    func unaskedTypes(among types: [HealthType]) async -> [HealthType] {
        types.filter { !askedTypes.contains($0) }
    }

    func requestAccess(to types: [HealthType]) async {
        if let autoAnswer {
            record(types, allowed: autoAnswer)
            return
        }
        await withCheckedContinuation { continuation in
            promptContinuation = continuation
            pendingPrompt = types
        }
    }

    /// Called by the mock alert.
    func answerPrompt(allow: Bool) {
        guard let types = pendingPrompt else { return }
        record(types, allowed: allow)
        pendingPrompt = nil
        promptContinuation?.resume()
        promptContinuation = nil
    }

    func read(_ kind: WidgetKind, today: Date) async -> WidgetData {
        try? await Task.sleep(for: readDelay)
        let canRead = { (type: HealthType) in self.allowedTypes.contains(type) }
        switch kind {
        case .heartLine:
            return .heart(canRead(.restingHeartRate) ? MockData.heartThisMonth(today: today) : [])
        case .sleepBars:
            return .sleep(canRead(.sleep) ? MockData.sleepLastWeek(today: today) : [])
        case .stepsRing:
            return .steps(count: canRead(.steps) ? MockData.steps : 0, goal: MockData.stepsGoal)
        case .sleepAndHeart:
            return .sleepAndHeart(
                sleep: canRead(.sleep) ? MockData.sleepLastWeek(today: today) : [],
                heart: canRead(.restingHeartRate) ? MockData.heartLastWeek(today: today) : []
            )
        }
    }

    /// Debug: pretend every type was asked for and allowed.
    func allowAll() {
        record(HealthType.allCases, allowed: true)
    }

    func reset() {
        askedTypes = []
        allowedTypes = []
    }

    private func record(_ types: [HealthType], allowed: Bool) {
        askedTypes.formUnion(types)
        if allowed { allowedTypes.formUnion(types) }
    }
}
