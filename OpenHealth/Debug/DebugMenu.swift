#if DEBUG
import SwiftUI

/// Debug builds only. Open it by long-pressing "Summary".
/// The same options work as launch arguments: `-debugOffline`, `-debugSignedIn`,
/// `-debugSampleWidgets`, and `-debugScene <picture name>` to open a screen as in a design picture.
struct DebugMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var healthSyncResult: String?

    private var maker: MockWidgetMaker? { app.widgetMaker as? MockWidgetMaker }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Offline (every request gives 3c)", isOn: Binding(
                        get: { maker?.isOffline ?? false },
                        set: { maker?.isOffline = $0 }
                    ))
                }
                Section("Start state") {
                    Button("Start signed in") {
                        DebugOptions.signIn(app)
                        dismiss()
                    }
                    Button("Start with the three S1 widgets") {
                        DebugOptions.addSampleWidgets(app)
                        dismiss()
                    }
                }
                if let healthSync = app.healthSync {
                    Section {
                        Button("Sync Health data") {
                            Task { healthSyncResult = await DebugOptions.syncHealth(healthSync) }
                        }
                    } footer: {
                        if let healthSyncResult { Text(healthSyncResult) }
                    }
                }
                Section {
                    Button("Reset", role: .destructive) {
                        DebugOptions.reset(app)
                        dismiss()
                    }
                } footer: {
                    Text("Signs out, removes all widgets, forgets Health answers and goes back online.")
                }
            }
            .navigationTitle("Debug")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

@MainActor
enum DebugOptions {
    static func signIn(_ app: AppModel) {
        app.debugSetAccount(Account(name: MockData.name))
    }

    /// The S1 widgets, as if they had been made and allowed earlier.
    static func addSampleWidgets(_ app: AppModel) {
        signIn(app)
        (app.healthReader as? MockHealthStore)?.allowAll()
        app.widgets = WidgetItem.sampleSummary
        app.isEditing = false
    }

    static func syncHealth(_ healthSync: SyncEngine) async -> String {
        do {
            let report = try await healthSync.requestAccessAndSync()
            let lines = report.outcomes.sorted { $0.key < $1.key }.map { identifier, outcome in
                let name = identifier.replacingOccurrences(of: #"^HK\w+TypeIdentifier"#, with: "", options: .regularExpression)
                return switch outcome {
                case .synced(let added, let deleted, let skipped): "\(name): \(added) new, \(deleted) deleted, \(skipped) skipped"
                case .failed(let error): "\(name): failed (\(error))"
                }
            }
            return (lines + ["Routes linked: \(report.routesLinked)"]).joined(separator: "\n")
        } catch {
            return "Couldn't ask for Health access: \(error.localizedDescription)"
        }
    }

    static func reset(_ app: AppModel) {
        app.sheet = nil
        app.isEditing = false
        app.widgets = []
        app.debugSetAccount(nil)
        (app.healthReader as? MockHealthStore)?.reset()
        (app.widgetMaker as? MockWidgetMaker)?.isOffline = false
    }

    static func applyLaunchArguments(to app: AppModel) {
        let defaults = UserDefaults.standard
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-debugSignedIn") { signIn(app) }
        if arguments.contains("-debugSampleWidgets") { addSampleWidgets(app) }
        if arguments.contains("-debugOffline") { (app.widgetMaker as? MockWidgetMaker)?.isOffline = true }
        if let scene = defaults.string(forKey: "debugScene") { DebugScene(rawValue: scene)?.apply(to: app) }
    }
}

/// Opens the app as in a design picture, for screenshots. Names match `open-health-design/screens/`.
enum DebugScene: String {
    case firstOpen = "1-first-open"
    case consent = "2-consent-sign-in"
    case describe = "2b-describe"
    case making = "3-making"
    case unsupported = "3b-error-unsupported"
    case offline = "3c-error-offline"
    case permission = "4-permission"
    case reading = "6-reading-health"
    case oneWidget = "7-summary-one-widget"
    case permissionLater = "8-permission-later-widget"
    case permissionTwo = "8b-permission-two-types"
    case noData = "9-no-data"
    case summary = "S1-summary"
    case editMode = "S2-edit-mode"
    case account = "S4-account"
    case signedOut = "S5-account-signed-out"
    case healthAccess = "S6-health-access"
    case describeKeyboard = "2b-describe-keyboard"
    case unsupportedKeyboard = "3b-error-unsupported-keyboard"
    case offlineKeyboard = "3c-error-offline-keyboard"
    case healthSheet = "5-ios-health-sheet"
    case healthSheetTwo = "8c-ios-health-sheet-two-types"

    @MainActor
    func apply(to app: AppModel) {
        let heart = "Track my resting heart rate this month"
        switch self {
        case .firstOpen:
            break
        case .consent:
            app.openNewWidget()
        case .describe:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: heart)
        case .making:
            DebugOptions.signIn(app)
            openFlow(app, .making, text: heart)
        case .unsupported:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: "Show my screen time this week",
                     error: .unsupported(message: "Apple Health doesn't record screen time. Try an example below."))
        case .offline:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: heart, error: .offline)
        case .permission:
            DebugOptions.signIn(app)
            openFlow(app, .permission(kind: .heartLine, types: [.restingHeartRate]), text: heart)
        case .permissionLater:
            DebugOptions.signIn(app)
            openFlow(app, .permission(kind: .sleepBars, types: [.sleep]), text: "Chart how long I slept each night this week")
        case .permissionTwo:
            DebugOptions.signIn(app)
            openFlow(app, .permission(kind: .sleepAndHeart, types: [.sleep, .restingHeartRate]),
                     text: "Compare my sleep with my resting heart rate this week")
        case .reading:
            DebugOptions.signIn(app)
            app.widgets = [.preview(.heartLine, state: .reading)]
        case .oneWidget:
            DebugOptions.signIn(app)
            app.widgets = [.preview(.heartLine)]
        case .noData:
            DebugOptions.signIn(app)
            app.widgets = [.preview(.heartLine, state: .noData)]
        case .summary:
            DebugOptions.addSampleWidgets(app)
        case .editMode:
            DebugOptions.addSampleWidgets(app)
            app.isEditing = true
        case .account:
            DebugOptions.signIn(app)
            app.openAccount()
        case .signedOut:
            app.openAccount()
        case .healthAccess:
            DebugOptions.signIn(app)
            app.openAccount()
            app.accountPath = [.healthAccess]
        case .describeKeyboard:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: heart, typing: true)
        case .unsupportedKeyboard:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: "Show my screen time this week",
                     error: .unsupported(message: "Apple Health doesn't record screen time. Try an example below."), typing: true)
        case .offlineKeyboard:
            DebugOptions.signIn(app)
            openFlow(app, .describe, text: heart, error: .offline, typing: true)
        case .healthSheet:
            DebugOptions.signIn(app)
            openFlow(app, .permission(kind: .heartLine, types: [.restingHeartRate]), text: heart)
            continueAfterAppearing(app)
        case .healthSheetTwo:
            DebugOptions.signIn(app)
            openFlow(app, .permission(kind: .sleepAndHeart, types: [.sleep, .restingHeartRate]),
                     text: "Compare my sleep with my resting heart rate this week")
            continueAfterAppearing(app)
        }
    }

    @MainActor
    private func openFlow(_ app: AppModel, _ step: NewWidgetFlow.Step, text: String, error: MakeWidgetError? = nil, typing: Bool = false) {
        app.openNewWidget()
        if case .newWidget(let flow) = app.sheet {
            flow.previewJump(to: step, text: text, error: error)
            flow.focusesTextOnAppear = typing
        }
    }

    /// Taps "Continue" once the sheet is up, so the mock Health dialog shows.
    @MainActor
    private func continueAfterAppearing(_ app: AppModel) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            if case .newWidget(let flow) = app.sheet { flow.continueToHealth() }
        }
    }
}
#endif
