import SwiftUI

@main
struct OpenHealthApp: App {
    @State private var app: AppModel = {
        #if DEBUG
        // UI tests and screenshots pass `-mockSignIn` to skip the real Apple ID sheet.
        let app = ProcessInfo.processInfo.arguments.contains("-mockSignIn") ? AppModel.mock() : AppModel.live()
        #else
        let app = AppModel.live()
        #endif
        #if DEBUG
        DebugOptions.applyLaunchArguments(to: app)
        #endif
        return app
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.light)
        }
    }
}

/// Summary with its two sheets.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var presented: AppModel.Sheet?

    var body: some View {
        @Bindable var app = app
        SummaryView()
            .task { await app.restoreSession() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { Task { await app.syncHealth() } }
            }
            .sheet(item: $app.sheet, onDismiss: dismissed) { sheet in
                Group {
                    switch sheet {
                    case .newWidget(let flow): NewWidgetSheet(flow: flow)
                    case .account: AccountSheet()
                    }
                }
                .onAppear { presented = sheet }
            }
    }

    private func dismissed() {
        if let presented { app.sheetDismissed(presented) }
        presented = nil
    }
}

#Preview("App") {
    RootView().environment(AppModel.preview())
}
