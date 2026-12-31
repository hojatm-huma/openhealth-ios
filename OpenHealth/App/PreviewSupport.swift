import Foundation

// Ready-made states for SwiftUI previews and the debug menu.

extension WidgetItem {
    static func preview(_ kind: WidgetKind, state: State? = nil, today: Date = MockData.today) -> WidgetItem {
        WidgetItem(request: kind.title, kind: kind, state: state ?? .loaded(loadedData(kind, today: today)))
    }

    /// The three S1 widgets.
    static var sampleSummary: [WidgetItem] {
        [.preview(.heartLine), .preview(.sleepBars), .preview(.stepsRing)]
    }

    static func loadedData(_ kind: WidgetKind, today: Date) -> WidgetData {
        switch kind {
        case .heartLine: .heart(MockData.heartThisMonth(today: today))
        case .sleepBars: .sleep(MockData.sleepLastWeek(today: today))
        case .stepsRing: .steps(count: MockData.steps, goal: MockData.stepsGoal)
        case .sleepAndHeart: .sleepAndHeart(sleep: MockData.sleepLastWeek(today: today), heart: MockData.heartLastWeek(today: today))
        }
    }
}

extension AppModel {
    static func preview(widgets: [WidgetItem] = [], editing: Bool = false, signedIn: Bool = false) -> AppModel {
        let app = AppModel(
            today: MockData.today,
            signInService: MockSignInService(),
            widgetMaker: MockWidgetMaker(),
            healthReader: MockHealthStore(),
            account: signedIn ? Account(name: MockData.name) : nil
        )
        app.widgets = widgets
        app.isEditing = editing
        return app
    }
}

extension NewWidgetFlow {
    static func preview(
        _ step: Step,
        text: String = "Track my resting heart rate this month",
        error: MakeWidgetError? = nil
    ) -> NewWidgetFlow {
        let flow = NewWidgetFlow(
            startSignedIn: step != .consent,
            today: MockData.today,
            signInService: MockSignInService(),
            widgetMaker: MockWidgetMaker(),
            healthReader: MockHealthStore()
        )
        flow.previewJump(to: step, text: text, error: error)
        return flow
    }
}
