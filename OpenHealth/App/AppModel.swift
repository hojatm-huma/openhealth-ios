import Foundation
import Observation
import SwiftUI

enum AccountRoute: Hashable {
    case healthAccess
}

/// Everything the app keeps in memory: who is signed in, the Summary cards and which sheet is open.
@MainActor
@Observable
final class AppModel {
    enum Sheet: Identifiable, Equatable {
        case newWidget(NewWidgetFlow)
        case account

        var id: String {
            switch self {
            case .newWidget(let flow): "newWidget-\(ObjectIdentifier(flow).hashValue)"
            case .account: "account"
            }
        }

        static func == (lhs: Sheet, rhs: Sheet) -> Bool { lhs.id == rhs.id }
    }

    private(set) var account: Account?
    var widgets: [WidgetItem] = []
    var isEditing = false
    var sheet: Sheet?
    /// Screens pushed inside the Account sheet.
    var accountPath: [AccountRoute] = []

    /// The date every screen and request uses. Fixed in mock mode.
    let today: Date
    let signInService: SignInService
    let widgetMaker: WidgetMaker
    let healthReader: HealthReader
    let healthSync: SyncEngine?

    var isSignedIn: Bool { account != nil }

    init(
        today: Date,
        signInService: SignInService,
        widgetMaker: WidgetMaker,
        healthReader: HealthReader,
        healthSync: SyncEngine? = nil,
        account: Account? = nil
    ) {
        self.today = today
        self.signInService = signInService
        self.widgetMaker = widgetMaker
        self.healthReader = healthReader
        self.healthSync = healthSync
        self.account = account
    }

    /// The app wired to mocks, fixed to Sunday, December 27, 2026.
    static func mock(
        makeDelay: Duration = .seconds(2),
        readDelay: Duration = .seconds(2),
        signInDelay: Duration = .milliseconds(300)
    ) -> AppModel {
        AppModel(
            today: MockData.today,
            signInService: MockSignInService(delay: signInDelay),
            widgetMaker: MockWidgetMaker(delay: makeDelay),
            healthReader: MockHealthStore(readDelay: readDelay)
        )
    }

    /// The app with real Sign in with Apple. Making widgets and Health are still mocks,
    /// so the date stays fixed to match their sample data.
    static func live() -> AppModel {
        AppModel(
            today: MockData.today,
            signInService: AppleSignInService(),
            widgetMaker: MockWidgetMaker(),
            healthReader: MockHealthStore(),
            healthSync: makeHealthSync()
        )
    }

    private static func makeHealthSync() -> SyncEngine? {
        guard HealthKitSampleSource.isAvailable else { return nil }
        return SyncEngine(openDatabase: { try HealthDatabase.open() }, source: HealthKitSampleSource())
    }

    func syncHealth() async {
        _ = await healthSync?.sync()
    }

    // MARK: Sheets

    /// "Add Widget" on screen 1 or "Add" in edit mode.
    func openNewWidget() {
        let flow = NewWidgetFlow(
            startSignedIn: isSignedIn,
            today: today,
            signInService: signInService,
            widgetMaker: widgetMaker,
            healthReader: healthReader
        )
        flow.onSignedIn = { [weak self] account in self?.account = account }
        flow.onFinish = { [weak self] kind, request in self?.finishNewWidget(kind: kind, request: request) }
        flow.onCancel = { [weak self] in self?.sheet = nil }
        sheet = .newWidget(flow)
    }

    func openAccount() {
        accountPath = []
        sheet = .account
    }

    /// Called when the sheet goes away by any means, including a swipe down.
    func sheetDismissed(_ dismissed: Sheet) {
        if case .newWidget(let flow) = dismissed { flow.cancel() }
    }

    // MARK: Widgets

    private func finishNewWidget(kind: WidgetKind, request: String) {
        sheet = nil
        let item = WidgetItem(request: request, kind: kind)
        widgets.append(item)
        Task { await load(item.id) }
    }

    /// Reads Health for a card and replaces its spinner with the result.
    func load(_ id: UUID) async {
        guard let kind = widgets.first(where: { $0.id == id })?.kind else { return }
        let data = await healthReader.read(kind, today: today)
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].state = data.isEmpty ? .noData : .loaded(data)
    }

    func remove(_ id: UUID) {
        widgets.removeAll { $0.id == id }
        if widgets.isEmpty { isEditing = false }
    }

    /// Moves the dragged card to where another card is.
    func move(_ id: UUID, to targetID: UUID) {
        guard id != targetID,
              let from = widgets.firstIndex(where: { $0.id == id }),
              let to = widgets.firstIndex(where: { $0.id == targetID }) else { return }
        widgets.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    }

    // MARK: Account

    /// At launch: picks up the account kept from last time.
    func restoreSession() async {
        guard account == nil, let account = await signInService.restoreSession() else { return }
        self.account = account
    }

    func signIn() async {
        guard let account = try? await signInService.signIn() else { return }
        self.account = account
    }

    func signOut() async {
        await signInService.signOut()
        endSession()
    }

    func deleteAccount() async {
        // If the server couldn't delete the account, stay signed in rather than pretend it's gone.
        guard (try? await signInService.deleteAccount()) != nil else { return }
        endSession()
    }

    /// Both sign out and delete end on screen 1, signed out, with no widgets.
    private func endSession() {
        account = nil
        widgets = []
        isEditing = false
        sheet = nil
    }

    #if DEBUG
    /// Debug menu only.
    func debugSetAccount(_ account: Account?) { self.account = account }
    #endif
}
