import SwiftUI

/// Screens 2b, 3b and 3c. The errors are this screen with a message at the top.
///
/// Keyboard rule: when the keyboard is up the icon hides, and the title hides too if there is an
/// error. The examples and text box then sit just above the keyboard.
struct DescribeView: View {
    @Bindable var flow: NewWidgetFlow
    @FocusState private var isTyping: Bool

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    if let error = flow.error {
                        ErrorBanner(error: error) { flow.send() }
                            .transition(.opacity)
                    }
                    VStack(spacing: 24) {
                        heading
                        if !isTyping { examples }
                    }
                    Spacer(minLength: 0)
                    if isTyping { examples }
                    textBox
                }
                .padding(.horizontal, Theme.Metrics.sideMargin)
                .padding(.bottom, 16)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { if flow.focusesTextOnAppear { isTyping = true } }
        .animation(.easeInOut(duration: 0.2), value: isTyping)
        .animation(.easeInOut(duration: 0.2), value: flow.error)
        .onChange(of: flow.error) { _, error in
            if let error {
                AccessibilityNotification.Announcement(error.message).post()
            }
        }
    }

    @ViewBuilder private var heading: some View {
        let showsTitle = !(isTyping && flow.error != nil)
        if showsTitle {
            VStack(spacing: 10) {
                if !isTyping {
                    StepIconTile(icon: .describe)
                        .padding(.bottom, 4)
                }
                Text("What would you like to keep an eye on?")
                    .font(Theme.Fonts.stepTitle)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 20)
            .padding(.top, flow.error == nil ? 24 : 0)
        }
    }

    private var examples: some View {
        VStack(spacing: 8) {
            ExampleButton(text: NewWidgetFlow.examples[0], dot: Theme.Colors.stepsRing) {
                flow.useExample(NewWidgetFlow.examples[0])
            }
            ExampleButton(text: NewWidgetFlow.examples[1], dot: Theme.Colors.sleepChart) {
                flow.useExample(NewWidgetFlow.examples[1])
            }
        }
    }

    private var textBox: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField("", text: $flow.text, axis: .vertical)
                .font(Theme.Fonts.body)
                .lineLimit(2...6)
                .focused($isTyping)
                .frame(minHeight: 44, alignment: .topLeading)
                .accessibilityLabel("Describe your widget")
            Button { flow.send() } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: Theme.Metrics.minTap, height: Theme.Metrics.minTap)
                    .background(flow.canSend ? Theme.Colors.accent : Theme.Colors.disabled, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!flow.canSend)
            .accessibilityLabel("Make widget")
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous).stroke(Theme.Colors.separator))
        .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
    }
}

private struct ExampleButton: View {
    let text: String
    let dot: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(dot).frame(width: 8, height: 8)
                Text(text)
                    .font(Theme.Fonts.card)
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Fills in the text box")
    }
}

/// The message at the top of 3b and 3c.
private struct ErrorBanner: View {
    let error: MakeWidgetError
    let tryAgain: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.title3)
                .foregroundStyle(Theme.Colors.destructive)
                .accessibilityHidden(true)
            Text(error.message)
                .font(Theme.Fonts.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if error == .offline {
                Button("Try Again", action: tryAgain)
                    .font(Theme.Fonts.card.weight(.semibold))
                    .foregroundStyle(Theme.Colors.accent)
                    .padding(.horizontal, 4)
                    .frame(minHeight: Theme.Metrics.minTap)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(minHeight: Theme.Metrics.minTap)
        .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

#Preview("2b Describe") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.describe))
    }
    .environment(AppModel.preview())
}

#Preview("2b Describe, empty") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.describe, text: ""))
    }
    .environment(AppModel.preview())
}

#Preview("3b Unsupported") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(
            .describe,
            text: "Show my screen time this week",
            error: .unsupported(message: "Apple Health doesn't record screen time. Try an example below.")
        ))
    }
    .environment(AppModel.preview())
}

#Preview("3c Offline") {
    Color.gray.sheet(isPresented: .constant(true)) {
        NewWidgetSheet(flow: .preview(.describe, error: .offline))
    }
    .environment(AppModel.preview())
}
