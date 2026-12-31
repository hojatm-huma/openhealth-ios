import Foundation
import Observation

/// The steps of the "New widget" sheet. Owns the text, the error and the request in flight.
@MainActor
@Observable
final class NewWidgetFlow {
    enum Step: Equatable {
        /// Screen 2: consent and sign in.
        case consent
        /// Screen 2b, and 3b / 3c when `error` is set.
        case describe
        /// Screen 3.
        case making
        /// Screens 4 / 8 / 8b. `types` are only those never asked for before.
        case permission(kind: WidgetKind, types: [HealthType])
    }

    private(set) var step: Step
    /// The text box. Editing it clears an error.
    var text: String = "" {
        didSet { if text != oldValue { error = nil } }
    }
    private(set) var error: MakeWidgetError?
    /// The text that was sent, shown on Making and Permission.
    private(set) var sentRequest: String = ""
    private(set) var isSigningIn = false
    private(set) var isFinished = false
    /// Opens the keyboard when the describe step appears. Used by debug scenes.
    @ObservationIgnored var focusesTextOnAppear = false

    @ObservationIgnored var onSignedIn: (Account) -> Void = { _ in }
    @ObservationIgnored var onFinish: (WidgetKind, String) -> Void = { _, _ in }
    @ObservationIgnored var onCancel: () -> Void = {}

    @ObservationIgnored private let today: Date
    @ObservationIgnored private let signInService: SignInService
    @ObservationIgnored private let widgetMaker: WidgetMaker
    @ObservationIgnored private let healthReader: HealthReader
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isCancelled = false

    static let examples = [
        "Show my steps today against my goal",
        "Chart how long I slept each night this week",
    ]

    init(
        startSignedIn: Bool,
        today: Date,
        signInService: SignInService,
        widgetMaker: WidgetMaker,
        healthReader: HealthReader
    ) {
        self.step = startSignedIn ? .describe : .consent
        self.today = today
        self.signInService = signInService
        self.widgetMaker = widgetMaker
        self.healthReader = healthReader
    }

    var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Actions

    /// The Apple button on screen 2.
    func signIn() {
        guard !isSigningIn else { return }
        isSigningIn = true
        task = Task {
            defer { isSigningIn = false }
            guard let account = try? await signInService.signIn(), !isCancelled else { return }
            onSignedIn(account)
            step = .describe
        }
    }

    /// Tapping an example fills the text box. It doesn't send.
    func useExample(_ example: String) {
        text = example
    }

    /// The arrow button, and "Try Again".
    func send() {
        guard canSend, step == .describe else { return }
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        error = nil
        sentRequest = request
        step = .making
        task = Task {
            do throws(MakeWidgetError) {
                let kind = try await widgetMaker.makeWidget(from: request, today: today)
                guard !isCancelled else { return }
                let unasked = await healthReader.unaskedTypes(among: kind.healthTypes)
                guard !isCancelled else { return }
                if unasked.isEmpty {
                    finish(kind)
                } else {
                    step = .permission(kind: kind, types: unasked)
                }
            } catch {
                guard !isCancelled else { return }
                step = .describe
                self.error = error
            }
        }
    }

    /// The pencil box on the permission screen. Goes back to 2b with the text kept.
    func editRequest() {
        guard case .permission = step else { return }
        step = .describe
    }

    /// "Continue" on the permission screen opens the Health sheet.
    func continueToHealth() {
        guard case .permission(let kind, let types) = step else { return }
        task = Task {
            await healthReader.requestAccess(to: types)
            guard !isCancelled else { return }
            finish(kind)
        }
    }

    /// "Cancel": drop the request and add nothing.
    func cancel() {
        guard !isFinished, !isCancelled else { return }
        isCancelled = true
        task?.cancel()
        onCancel()
    }

    private func finish(_ kind: WidgetKind) {
        guard !isFinished, !isCancelled else { return }
        isFinished = true
        onFinish(kind, sentRequest)
    }

    /// Waits for the work in flight. Tests only.
    func waitForTask() async {
        await task?.value
    }

    /// Previews and debug scenes: show a step without running the mocks.
    func previewJump(to step: Step, text: String, error: MakeWidgetError? = nil) {
        self.text = text
        self.sentRequest = text
        self.step = step
        self.error = error
    }
}
