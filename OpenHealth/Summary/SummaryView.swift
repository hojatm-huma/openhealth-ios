import SwiftUI
import UniformTypeIdentifiers

/// Screens 1, 6, 7, 9, S1 and S2.
struct SummaryView: View {
    @Environment(AppModel.self) private var app
    @State private var draggingID: UUID?
    #if DEBUG
    @State private var showsDebugMenu = false
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Metrics.cardGap) {
                header
                if app.widgets.isEmpty {
                    EmptySummaryCard { app.openNewWidget() }
                } else {
                    grid
                    footer
                }
            }
            .padding(.horizontal, Theme.Metrics.sideMargin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.Colors.background.ignoresSafeArea())
        .animation(.default, value: app.widgets.map(\.id))
        .animation(.default, value: app.isEditing)
        #if DEBUG
        .sheet(isPresented: $showsDebugMenu) { DebugMenu() }
        #endif
    }

    // MARK: Header

    /// Title and profile icon, or "Add" and "Done" in the same space so cards don't move.
    private var header: some View {
        HStack {
            if app.isEditing {
                Button { app.openNewWidget() } label: {
                    Label("Add", systemImage: "plus")
                        .labelStyle(AddLabelStyle())
                }
                .buttonStyle(CapsuleButtonStyle(leading: 14))
                Spacer()
                Button("Done") { app.isEditing = false }
                    .buttonStyle(CapsuleButtonStyle(filled: true))
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Summary")
                        .font(Theme.Fonts.summaryTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(app.today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(Theme.Fonts.small.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
                #if DEBUG
                .onLongPressGesture { showsDebugMenu = true }
                #endif
                Spacer()
                Button { app.openAccount() } label: {
                    AvatarView(size: 34, ring: true)
                        .frame(width: Theme.Metrics.minTap, height: Theme.Metrics.minTap)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Account")
            }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 46)
    }

    // MARK: Cards

    private var grid: some View {
        VStack(spacing: Theme.Metrics.cardGap) {
            ForEach(SummaryLayout.rows(for: app.widgets), id: \.self) { row in
                HStack(alignment: .top, spacing: Theme.Metrics.cardGap) {
                    ForEach(row, id: \.self) { id in
                        if let item = app.widgets.first(where: { $0.id == id }) {
                            card(item, wide: row.count == 1 && SummaryLayout.isFullWidth(item, in: app.widgets))
                        }
                    }
                    if row.count == 1, let id = row.first,
                       let item = app.widgets.first(where: { $0.id == id }),
                       !SummaryLayout.isFullWidth(item, in: app.widgets) {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func card(_ item: WidgetItem, wide: Bool) -> some View {
        let index = app.widgets.firstIndex(where: { $0.id == item.id }) ?? 0
        WidgetCardView(item: item)
            .wiggle(isOn: app.isEditing, seed: index)
            .overlay(alignment: .topLeading) {
                if app.isEditing {
                    RemoveButton(title: item.kind.title) { app.remove(item.id) }
                        .offset(x: -18, y: -18)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .opacity(draggingID == item.id ? 0.5 : 1)
            .modifier(ReorderModifier(item: item, isEditing: app.isEditing, draggingID: $draggingID))
            .accessibilityActions {
                if app.isEditing {
                    Button("Remove") { app.remove(item.id) }
                }
            }
    }

    @ViewBuilder private var footer: some View {
        if app.isEditing {
            Text("Drag a widget to move it.")
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .frame(minHeight: Theme.Metrics.buttonHeight, alignment: .top)
        } else {
            Button("Edit Summary") { app.isEditing = true }
                .buttonStyle(CapsuleButtonStyle(minHeight: Theme.Metrics.buttonHeight, leading: 28, trailing: 28))
                .padding(.top, 8)
        }
    }
}

/// Plus icon then text, 8 pt apart, as in S2.
private struct AddLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.fontWeight(.bold)
            configuration.title
        }
    }
}

// MARK: - Layout

enum SummaryLayout {
    /// The first card and every wide card take a full row; smaller cards sit two per row.
    static func isFullWidth(_ item: WidgetItem, in widgets: [WidgetItem]) -> Bool {
        item.kind.isWide || widgets.first?.id == item.id
    }

    static func rows(for widgets: [WidgetItem]) -> [[UUID]] {
        var rows: [[UUID]] = []
        var pending: UUID?
        for item in widgets {
            if isFullWidth(item, in: widgets) {
                if let waiting = pending { rows.append([waiting]); pending = nil }
                rows.append([item.id])
            } else if let waiting = pending {
                rows.append([waiting, item.id])
                pending = nil
            } else {
                pending = item.id
            }
        }
        if let waiting = pending { rows.append([waiting]) }
        return rows
    }
}

// MARK: - Empty state (screen 1)

struct EmptySummaryCard: View {
    let addWidget: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                StepIconTile(icon: .empty, shadowOpacity: 0.14)
                    .padding(.bottom, 4)
                Text("No widgets yet")
                    .font(Theme.Fonts.cardHeadline)
                    .accessibilityAddTraits(.isHeader)
                Text("Describe what you'd like to keep an eye on.")
                    .font(Theme.Fonts.card)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
            .multilineTextAlignment(.center)
            Button("Add Widget", action: addWidget)
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .cardStyle(padding: 24)
    }
}

// MARK: - Edit mode

private struct RemoveButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Theme.Colors.removeBadge, in: Circle())
                .frame(width: Theme.Metrics.minTap, height: Theme.Metrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title)")
    }
}

/// Small alternating tilt while editing. Off with Reduce Motion.
private struct Wiggle: ViewModifier {
    let isOn: Bool
    let seed: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilted = false

    private var angle: Double { [-0.5, 0.9, -0.9][seed % 3] }

    func body(content: Content) -> some View {
        let active = isOn && !reduceMotion
        content
            .rotationEffect(.degrees(active ? (tilted ? angle : -angle) : 0))
            .animation(active ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .default, value: tilted)
            .onChange(of: active, initial: true) { _, isActive in
                tilted = isActive
            }
    }
}

private extension View {
    func wiggle(isOn: Bool, seed: Int) -> some View {
        modifier(Wiggle(isOn: isOn, seed: seed))
    }
}

/// Drag to reorder while editing. Cards swap places as the drag passes over them.
private struct ReorderModifier: ViewModifier {
    let item: WidgetItem
    let isEditing: Bool
    @Binding var draggingID: UUID?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        if isEditing {
            content
                .onDrag {
                    draggingID = item.id
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: ReorderDropDelegate(target: item.id, app: app, draggingID: $draggingID))
        } else {
            content
        }
    }
}

private struct ReorderDropDelegate: DropDelegate {
    let target: UUID
    let app: AppModel
    @Binding var draggingID: UUID?

    func dropEntered(info: DropInfo) {
        guard let dragging = draggingID, dragging != target else { return }
        withAnimation { app.move(dragging, to: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}

// MARK: - Previews

#Preview("1 First open") {
    SummaryView().environment(AppModel.preview())
}

#Preview("6 Reading") {
    SummaryView().environment(AppModel.preview(widgets: [.preview(.heartLine, state: .reading)]))
}

#Preview("7 One widget") {
    SummaryView().environment(AppModel.preview(widgets: [.preview(.heartLine)]))
}

#Preview("9 No data") {
    SummaryView().environment(AppModel.preview(widgets: [.preview(.heartLine, state: .noData)]))
}

#Preview("S1 Summary") {
    SummaryView().environment(AppModel.preview(widgets: WidgetItem.sampleSummary))
}

#Preview("S2 Edit mode") {
    SummaryView().environment(AppModel.preview(widgets: WidgetItem.sampleSummary, editing: true))
}
