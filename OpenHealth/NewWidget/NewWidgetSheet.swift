import SwiftUI

/// The "New widget" sheet: consent, describe, making and permission steps.
struct NewWidgetSheet: View {
    @Bindable var flow: NewWidgetFlow

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.Colors.background.ignoresSafeArea())
                .navigationTitle("New widget")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { flow.cancel() }
                    }
                }
                .toolbarBackground(Theme.Colors.background, for: .navigationBar)
        }
        .tint(Theme.Colors.accent)
        .presentationDragIndicator(.visible)
        .mockHealthPrompt()
    }

    @ViewBuilder private var content: some View {
        switch flow.step {
        case .consent:
            ConsentView(title: "Your words, your data", isBusy: flow.isSigningIn) { flow.signIn() }
        case .describe:
            DescribeView(flow: flow)
        case .making:
            MakingView(request: flow.sentRequest)
        case .permission(let kind, let types):
            PermissionView(
                request: flow.sentRequest,
                kind: kind,
                types: types,
                onEdit: { flow.editRequest() },
                onContinue: { flow.continueToHealth() }
            )
        }
    }
}

// MARK: - Screen 2 and S5: consent

/// The privacy explanation with the Apple button. Used by the sheet and by Account when signed out.
struct ConsentView: View {
    let title: String
    var isBusy = false
    let onSignIn: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    StepIconTile(icon: .privacy)
                        .padding(.bottom, 4)
                    Text(title)
                        .font(Theme.Fonts.stepTitle)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: 12) {
                    ConsentRow(symbol: "bubble.left", text: "What you type, today's date and your time zone go through our server to Anthropic, whose AI works out your widget.")
                    ConsentRow(symbol: "heart.square", text: "Your Health data is never sent. Your widget reads it on your iPhone.")
                    ConsentRow(symbol: "person.crop.circle", text: "You sign in so only account holders can use our server. You can delete your account at any time.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Text("By continuing, you agree to send your requests to Anthropic.")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 64)
                MockSignInWithAppleButton(isBusy: isBusy, action: onSignIn)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .background(Theme.Colors.background)
        }
    }
}

private struct ConsentRow: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Theme.Colors.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.Fonts.card)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Screen 3: making

struct MakingView: View {
    let request: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Theme.Colors.spinnerTrack, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: 0.25)
                        .stroke(Theme.Colors.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(spinning ? 360 : 0))
                    StepIconTile(icon: .making, size: 60)
                }
                .padding(2)
                .frame(width: 112, height: 112)
                .padding(.bottom, 12)
                Text("Making your widget")
                    .font(Theme.Fonts.stepTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("“\(request)”")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.quoteText)
                    .padding(.horizontal, 24)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 36)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { spinning = true }
        }
    }
}

// MARK: - Previews

#Preview("2 Consent and sign in") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.consent))
    }
    .environment(AppModel.preview())
}

#Preview("3 Making") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.making))
    }
    .environment(AppModel.preview())
}
