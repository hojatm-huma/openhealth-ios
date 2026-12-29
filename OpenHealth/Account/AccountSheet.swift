import SwiftUI

/// S4 when signed in, S5 when signed out. S6 is pushed from S4.
struct AccountSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isSigningIn = false

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.accountPath) {
            Group {
                if let account = app.account {
                    SignedInAccountView(account: account)
                } else {
                    ConsentView(title: "You're not signed in", isBusy: isSigningIn) {
                        isSigningIn = true
                        Task {
                            await app.signIn()
                            isSigningIn = false
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.background.ignoresSafeArea())
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .toolbarBackground(Theme.Colors.background, for: .navigationBar)
            .navigationDestination(for: AccountRoute.self) { route in
                switch route {
                case .healthAccess: HealthAccessStepsView()
                }
            }
        }
        .tint(Theme.Colors.accent)
        .presentationDragIndicator(.visible)
    }
}

/// S4.
private struct SignedInAccountView: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @State private var confirmsDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack(spacing: 14) {
                    AvatarView(size: 48)
                    Text(account.displayName)
                        .font(Theme.Fonts.button)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
                .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
                .accessibilityElement(children: .combine)

                NavigationLink(value: AccountRoute.healthAccess) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Health access")
                                .font(Theme.Fonts.body)
                                .foregroundStyle(.black)
                            Text("Change what your widgets can read")
                                .font(Theme.Fonts.small)
                                .foregroundStyle(Theme.Colors.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color(hex: 0x8E8E93))
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
                    .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)

                Button("Sign Out") { Task { await app.signOut() } }
                    .buttonStyle(CardRowButtonStyle())

                Button("Delete Account…") { confirmsDelete = true }
                    .buttonStyle(CardRowButtonStyle(color: Theme.Colors.destructive))
                    .confirmationDialog("Delete your account?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                        Button("Delete Account", role: .destructive) { Task { await app.deleteAccount() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Your widgets are removed and you're signed out.")
                    }
            }
            .padding(.horizontal, Theme.Metrics.sideMargin)
            .padding(.top, 8)
        }
    }
}

/// S6: the four steps to change Health access in Settings.
struct HealthAccessStepsView: View {
    private let steps: [(String, String?)] = [
        ("Open the Settings app", nil),
        ("Tap Privacy & Security", nil),
        ("Tap Health", nil),
        ("Tap Open Health", "Turn on what your widgets need"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Change what your widgets can read in iPhone Settings.")
                    .font(Theme.Fonts.card)
                    .foregroundStyle(Theme.Colors.secondaryText)
                    .padding(.horizontal, 16)
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(spacing: 14) {
                            Text("\(index + 1)")
                                .font(Theme.Fonts.card.weight(.semibold))
                                .frame(width: 28, height: 28)
                                .background(Theme.Colors.background, in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.0).font(Theme.Fonts.body)
                                if let detail = step.1 {
                                    Text(detail)
                                        .font(Theme.Fonts.small)
                                        .foregroundStyle(Theme.Colors.secondaryText)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        .frame(minHeight: 60)
                        .overlay(alignment: .top) {
                            if index > 0 { Rectangle().fill(Theme.Colors.separator).frame(height: 1) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Step \(index + 1). \(step.0)" + (step.1.map { ". \($0)" } ?? ""))
                    }
                }
                .padding(.horizontal, 16)
                .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
            }
            .padding(.horizontal, Theme.Metrics.sideMargin)
            .padding(.top, 8)
        }
        .background(Theme.Colors.background.ignoresSafeArea())
        .navigationTitle("Health access")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("S4 Account") {
    Color.gray.sheet(isPresented: .constant(true)) { AccountSheet() }
        .environment(AppModel.preview(signedIn: true))
}

#Preview("S4 Account, no name") {
    let app = AppModel.preview()
    #if DEBUG
    app.debugSetAccount(Account(name: nil))
    #endif
    return Color.gray.sheet(isPresented: .constant(true)) { AccountSheet() }
        .environment(app)
}

#Preview("S5 Signed out") {
    Color.gray.sheet(isPresented: .constant(true)) { AccountSheet() }
        .environment(AppModel.preview())
}

#Preview("S6 Health access") {
    NavigationStack { HealthAccessStepsView() }
}
