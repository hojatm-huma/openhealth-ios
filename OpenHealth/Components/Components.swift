import AuthenticationServices
import SwiftUI

/// Blue full-width button, height 50, radius 14.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: Theme.Metrics.buttonHeight)
            .background(
                isEnabled ? Theme.Colors.accent : Theme.Colors.disabled,
                in: RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// White capsule with blue text, like "Edit Summary" and "Add".
struct CapsuleButtonStyle: ButtonStyle {
    var filled = false
    var minHeight: CGFloat = Theme.Metrics.minTap
    var leading: CGFloat = 18
    var trailing: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .foregroundStyle(filled ? .white : Theme.Colors.accent)
            .frame(minHeight: minHeight)
            .background(filled ? Theme.Colors.accent : .white, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// White rounded row button, like "Sign Out" on Account.
struct CardRowButtonStyle: ButtonStyle {
    var color: Color = Theme.Colors.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.body)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: Theme.Metrics.buttonHeight)
            .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Gray person in a gray circle.
struct AvatarView: View {
    var size: CGFloat
    var ring = false

    var body: some View {
        Image(systemName: "person.fill")
            .font(.system(size: size * 0.5))
            .foregroundStyle(Theme.Colors.avatarGlyph)
            .frame(width: size, height: size)
            .background(Theme.Colors.avatar, in: Circle())
            .overlay { if ring { Circle().stroke(.white, lineWidth: 1.5) } }
            .accessibilityHidden(true)
    }
}

/// Apple's own "Sign in with Apple" button. Tapping it only calls `action`; the
/// `SignInService` runs the Apple ID sheet, so the same button works with the mock service.
struct AppleSignInButton: View {
    var isBusy = false
    let action: () -> Void

    var body: some View {
        AppleIDButton(action: action)
            .frame(maxWidth: .infinity)
            .frame(height: Theme.Metrics.buttonHeight)
            .overlay {
                if isBusy {
                    RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius, style: .continuous)
                        .fill(.black)
                        .overlay { ProgressView().tint(.white) }
                        .accessibilityLabel("Signing in")
                }
            }
            .disabled(isBusy)
    }
}

private struct AppleIDButton: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(authorizationButtonType: .signIn, authorizationButtonStyle: .black)
        button.cornerRadius = Theme.Metrics.buttonRadius
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}

#Preview("Sign in with Apple") {
    VStack(spacing: 12) {
        AppleSignInButton {}
        AppleSignInButton(isBusy: true) {}
    }
    .padding(24)
}

/// Gray "SAMPLE" tag on the permission screen's chart.
struct SampleTag: View {
    var body: some View {
        Text("Sample")
            .textCase(.uppercase)
            .font(Theme.Fonts.tag)
            .kerning(0.3)
            .foregroundStyle(Theme.Colors.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.Colors.sampleTag, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Small gray spinner.
struct Spinner: View {
    var size: CGFloat = 28
    var lineWidth: CGFloat = 3
    var color: Color = Theme.Colors.secondaryText
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().stroke(Theme.Colors.spinnerTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spinning = true }
        }
        .accessibilityHidden(true)
    }
}
