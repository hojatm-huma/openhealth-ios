import Foundation
import Testing
@testable import OpenHealth

// MARK: - Request table

@Suite("Request table")
struct RequestTableTests {
    private func kind(_ text: String) throws -> WidgetKind {
        try MockWidgetMaker.match(text)
    }

    private func error(_ text: String) -> MakeWidgetError? {
        do { _ = try MockWidgetMaker.match(text); return nil } catch { return error }
    }

    @Test func screenTimeIsUnsupported() {
        #expect(error("Show my screen time this week")
            == .unsupported(message: "Apple Health doesn't record screen time. Try an example below."))
    }

    @Test func compareNeedsSleepAndHeart() throws {
        let result = try kind("Compare my sleep with my resting heart rate this week")
        #expect(result == .sleepAndHeart)
        #expect(result.healthTypes == [.sleep, .restingHeartRate])
    }

    @Test func heart() throws {
        #expect(try kind("Track my resting heart rate this month") == .heartLine)
    }

    @Test(arguments: ["Chart how long I slept each night this week", "How is my sleep"])
    func sleep(_ text: String) throws {
        #expect(try kind(text) == .sleepBars)
    }

    @Test func steps() throws {
        #expect(try kind("Show my steps today against my goal") == .stepsRing)
    }

    @Test func anythingElseIsUnsupported() {
        #expect(error("Show my blood sugar")
            == .unsupported(message: "Apple Health may not record this. Try an example below."))
    }

    @Test func ignoresCase() throws {
        #expect(try kind("TRACK MY HEART") == .heartLine)
        #expect(error("SCREEN TIME please") != nil)
    }

    @Test func firstMatchWins() throws {
        // "screen time" beats everything, "compare" beats "heart" and "sleep", "heart" beats "sleep".
        #expect(error("Compare screen time with sleep") != nil)
        #expect(try kind("Compare heart and steps") == .sleepAndHeart)
        #expect(try kind("Heart rate while I sleep") == .heartLine)
        #expect(try kind("Sleep and steps") == .sleepBars)
    }

    @MainActor @Test func offlineFailsEveryRequest() async {
        let maker = MockWidgetMaker(delay: .zero)
        maker.isOffline = true
        await #expect(throws: MakeWidgetError.offline) {
            _ = try await maker.makeWidget(from: "Track my heart", today: MockData.today)
        }
    }
}

// MARK: - Only types not asked for before

@MainActor
@Suite("Health types not asked for before")
struct UnaskedTypesTests {
    private func makeApp(allow: Bool = true) -> (AppModel, MockHealthStore) {
        let store = MockHealthStore(readDelay: .zero, autoAnswer: allow)
        let app = AppModel(
            today: MockData.today,
            signInService: MockSignInService(delay: .zero),
            widgetMaker: MockWidgetMaker(delay: .zero),
            healthReader: store,
            account: Account(name: MockData.name)
        )
        return (app, store)
    }

    private func send(_ text: String, in app: AppModel) async -> NewWidgetFlow {
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { fatalError("No sheet") }
        flow.text = text
        flow.send()
        await flow.waitForTask()
        return flow
    }

    @Test func firstWidgetAsksForItsType() async {
        let (app, _) = makeApp()
        let flow = await send("Track my resting heart rate this month", in: app)
        #expect(flow.step == .permission(kind: .heartLine, types: [.restingHeartRate]))
    }

    @Test func laterWidgetListsOnlyNewTypes() async {
        let (app, store) = makeApp()
        await store.requestAccess(to: [.restingHeartRate])
        let flow = await send("Compare my sleep with my resting heart rate this week", in: app)
        #expect(flow.step == .permission(kind: .sleepAndHeart, types: [.sleep]))
    }

    @Test func refusedTypesCountAsAsked() async {
        let (app, store) = makeApp(allow: false)
        await store.requestAccess(to: [.sleep])
        #expect(await store.unaskedTypes(among: [.sleep, .steps]) == [.steps])
        _ = app
    }

    @Test func nothingNewSkipsPermissionAndAddsTheCard() async throws {
        let (app, store) = makeApp()
        await store.requestAccess(to: [.sleep, .restingHeartRate])
        let flow = await send("Compare my sleep with my resting heart rate this week", in: app)
        #expect(flow.isFinished)
        #expect(app.sheet == nil)
        #expect(app.widgets.map(\.kind) == [.sleepAndHeart])
    }

    @Test func continueAsksThenAddsAReadingCard() async throws {
        let (app, store) = makeApp()
        let flow = await send("Show my steps today against my goal", in: app)
        flow.continueToHealth()
        await flow.waitForTask()
        #expect(store.askedTypes == [.steps])
        #expect(app.sheet == nil)
        #expect(app.widgets.count == 1)
        #expect(app.widgets.first?.state == .reading)
        await app.load(app.widgets[0].id)
        #expect(app.widgets.first?.state == .loaded(.steps(count: 8_412, goal: 10_000)))
    }

    @Test func dontAllowShowsNoDataNotRefused() async throws {
        let (app, _) = makeApp(allow: false)
        let flow = await send("Track my resting heart rate this month", in: app)
        flow.continueToHealth()
        await flow.waitForTask()
        await app.load(app.widgets[0].id)
        #expect(app.widgets.first?.state == .noData)
    }
}

// MARK: - Cancel adds nothing

@MainActor
@Suite("Cancel")
struct CancelTests {
    private func makeApp(makeDelay: Duration = .zero) -> AppModel {
        AppModel(
            today: MockData.today,
            signInService: MockSignInService(delay: .zero),
            widgetMaker: MockWidgetMaker(delay: makeDelay),
            healthReader: MockHealthStore(readDelay: .zero, autoAnswer: true),
            account: Account(name: nil)
        )
    }

    private func flow(in app: AppModel) -> NewWidgetFlow {
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { fatalError("No sheet") }
        return flow
    }

    @Test func cancelOnDescribe() {
        let app = makeApp()
        let flow = flow(in: app)
        flow.text = "Track my heart"
        flow.cancel()
        #expect(app.sheet == nil)
        #expect(app.widgets.isEmpty)
    }

    @Test func cancelWhileMaking() async throws {
        let app = makeApp(makeDelay: .milliseconds(200))
        let flow = flow(in: app)
        flow.text = "Compare my sleep with my resting heart rate this week"
        flow.send()
        #expect(flow.step == .making)
        flow.cancel()
        await flow.waitForTask()
        #expect(app.sheet == nil)
        #expect(app.widgets.isEmpty)
        #expect(!flow.isFinished)
    }

    @Test func cancelOnPermission() async throws {
        let app = makeApp()
        let flow = flow(in: app)
        flow.text = "Track my resting heart rate this month"
        flow.send()
        await flow.waitForTask()
        #expect(flow.step == .permission(kind: .heartLine, types: [.restingHeartRate]))
        flow.cancel()
        #expect(app.sheet == nil)
        #expect(app.widgets.isEmpty)
        let store = try #require(app.healthReader as? MockHealthStore)
        #expect(store.askedTypes.isEmpty)
    }

    @Test func swipeDownCancels() async throws {
        let app = makeApp(makeDelay: .milliseconds(200))
        let flow = flow(in: app)
        let sheet = try #require(app.sheet)
        flow.text = "Track my heart"
        flow.send()
        app.sheet = nil
        app.sheetDismissed(sheet)
        await flow.waitForTask()
        #expect(app.widgets.isEmpty)
    }
}

// MARK: - Describe, errors and Summary

@MainActor
@Suite("Flow and Summary")
struct FlowTests {
    private func makeApp(signedIn: Bool = true) -> AppModel {
        AppModel(
            today: MockData.today,
            signInService: MockSignInService(delay: .zero),
            widgetMaker: MockWidgetMaker(delay: .zero),
            healthReader: MockHealthStore(readDelay: .zero, autoAnswer: true),
            account: signedIn ? Account(name: MockData.name) : nil
        )
    }

    @Test func signedOutStartsWithConsentThenDescribe() async throws {
        let app = makeApp(signedIn: false)
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { Issue.record("No sheet"); return }
        #expect(flow.step == .consent)
        flow.signIn()
        await flow.waitForTask()
        #expect(flow.step == .describe)
        #expect(app.account?.name == "Alex Morgan")
    }

    @Test func exampleFillsWithoutSending() {
        let app = makeApp()
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { Issue.record("No sheet"); return }
        #expect(!flow.canSend)
        flow.useExample(NewWidgetFlow.examples[0])
        #expect(flow.text == "Show my steps today against my goal")
        #expect(flow.step == .describe)
        #expect(flow.canSend)
    }

    @Test func errorKeepsTextAndEditingClearsIt() async {
        let app = makeApp()
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { Issue.record("No sheet"); return }
        flow.text = "Show my screen time this week"
        flow.send()
        await flow.waitForTask()
        #expect(flow.step == .describe)
        #expect(flow.text == "Show my screen time this week")
        #expect(flow.error != nil)
        flow.text += "!"
        #expect(flow.error == nil)
    }

    @Test func editRequestKeepsText() async {
        let app = makeApp()
        app.openNewWidget()
        guard case .newWidget(let flow) = app.sheet else { Issue.record("No sheet"); return }
        flow.text = "Track my resting heart rate this month"
        flow.send()
        await flow.waitForTask()
        flow.editRequest()
        #expect(flow.step == .describe)
        #expect(flow.text == "Track my resting heart rate this month")
    }

    @Test func removingLastCardLeavesEditModeAndStaysSignedIn() {
        let app = makeApp()
        app.widgets = [.preview(.heartLine)]
        app.isEditing = true
        app.remove(app.widgets[0].id)
        #expect(app.widgets.isEmpty)
        #expect(!app.isEditing)
        #expect(app.isSignedIn)
    }

    @Test func signOutAndDeleteClearEverything() async {
        let app = makeApp()
        app.widgets = WidgetItem.sampleSummary
        await app.signOut()
        #expect(!app.isSignedIn && app.widgets.isEmpty)
        await app.signIn()
        app.widgets = WidgetItem.sampleSummary
        await app.deleteAccount()
        #expect(!app.isSignedIn && app.widgets.isEmpty)
    }

    @Test func nameIsSharedOnlyOnFirstSignIn() async throws {
        let service = MockSignInService(delay: .zero)
        #expect(try await service.signIn().displayName == "Alex Morgan")
        #expect(try await service.signIn().displayName == "Signed in")
    }

    @Test func reorder() {
        let app = makeApp()
        app.widgets = WidgetItem.sampleSummary
        let ids = app.widgets.map(\.id)
        app.move(ids[2], to: ids[0])
        #expect(app.widgets.map(\.id) == [ids[2], ids[0], ids[1]])
        app.move(ids[2], to: ids[1])
        #expect(app.widgets.map(\.id) == [ids[0], ids[1], ids[2]])
    }

    @Test func layoutRows() {
        let items = WidgetItem.sampleSummary
        #expect(SummaryLayout.rows(for: items) == [[items[0].id], [items[1].id, items[2].id]])
        let smallFirst = [items[1], items[2], items[0]]
        #expect(SummaryLayout.rows(for: smallFirst) == [[items[1].id], [items[2].id], [items[0].id]])
    }

    @Test func cardsMatchTheDesign() {
        let heart = MockData.heartThisMonth(today: MockData.today)
        #expect(heart.count == 27)
        #expect(heart.last?.value == 57)
        #expect(CardFormat.duration(minutes: CardFormat.average(MockData.sleepLastWeek(today: MockData.today))) == "7 h 10 min")
        let item = WidgetItem.preview(.heartLine)
        #expect(CardAccessibility.label(for: item)
            == "Resting heart rate. Latest, 57 beats per minute. This month, between 54 and 61.")
        let firstNight = MockData.sleepLastWeek(today: MockData.today).first!.date
        #expect(AppCalendar.calendar.component(.weekday, from: firstNight) == 1) // Sunday
    }
}
