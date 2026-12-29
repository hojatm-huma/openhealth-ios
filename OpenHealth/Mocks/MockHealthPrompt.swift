import SwiftUI

// Stand-in for the system Health sheet (screens 5 / 8c). iOS draws the real one, so it isn't built.
// When `HealthReader` is the real HealthKit version, this modifier does nothing.

extension View {
    func mockHealthPrompt() -> some View {
        modifier(MockHealthPromptModifier())
    }
}

private struct MockHealthPromptModifier: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        if let store = app.healthReader as? MockHealthStore {
            content.alert(
                "Mock Health access",
                isPresented: Binding(get: { store.pendingPrompt != nil }, set: { _ in }),
                presenting: store.pendingPrompt
            ) { _ in
                Button("Don't Allow", role: .cancel) { store.answerPrompt(allow: false) }
                Button("Allow") { store.answerPrompt(allow: true) }
            } message: { types in
                Text("Open Health would like to read: \(types.map(\.title).joined(separator: ", ")).")
            }
        } else {
            content
        }
    }
}
