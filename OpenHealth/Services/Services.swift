import Foundation

// The three seams where real code replaces the mocks. Views only see these protocols.

/// Signs the person in and out of the Open Health server.
///
/// Real version: `AppleSignInService`, which shows the Apple ID sheet, sends the identity token
/// to the Open Health server, and keeps the session in the Keychain.
@MainActor
protocol SignInService: AnyObject {
    /// The account from the last launch, if it is still valid. Called once at launch.
    func restoreSession() async -> Account?
    func signIn() async throws -> Account
    func signOut() async
    func deleteAccount() async throws
}

/// Turns what the person typed into a widget.
///
/// Real version: POST the request text, `today` and `TimeZone.current` to the Open Health
/// server, which asks Anthropic's API and returns a widget description.
@MainActor
protocol WidgetMaker: AnyObject {
    func makeWidget(from request: String, today: Date) async throws(MakeWidgetError) -> WidgetKind
}

/// Asks for and reads Apple Health data on the device.
///
/// Real version: `HKHealthStore`. `unaskedTypes` maps to
/// `getRequestStatusForAuthorization`, `requestAccess` to `requestAuthorization(toShare:read:)`,
/// and `read` to statistics / sample queries. HealthKit never says whether reading was refused,
/// so a refused type simply reads as empty.
@MainActor
protocol HealthReader: AnyObject {
    /// The types from `types` the app has never asked for, in the same order.
    func unaskedTypes(among types: [HealthType]) async -> [HealthType]
    /// Shows the system Health sheet. Returns when the person answers, whatever they chose.
    func requestAccess(to types: [HealthType]) async
    /// Reads what `kind` needs for the period ending `today`.
    func read(_ kind: WidgetKind, today: Date) async -> WidgetData
}

/// The calendar every date calculation uses.
enum AppCalendar {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}
