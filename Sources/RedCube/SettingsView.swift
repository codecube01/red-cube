import RedCubeCore
import SwiftUI

/// Sidebar with two panes and all targets, details on the right. Every change applies at once.
struct SettingsView: View {
    enum Page: Hashable { case general, alerts, target(UUID), newTarget }

    let model: AppModel
    @Bindable var edits: SettingsEdits
    @State var page: Page? = .general
    @State private var deleting: Target?
    private let texts = Texts.shared

    private var targets: [Target] { model.engine.config.targets }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
                .toolbar(removing: .sidebarToggle)
                .frame(minWidth: 210)
                .navigationSplitViewColumnWidth(min: 210, ideal: 210, max: 210)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { SavedMark(count: edits.savedCount) }
        }
        .navigationSplitViewStyle(.balanced)
        .alert(texts.t("settings.failed"), isPresented: isPresent($edits.failure)) {} message: { Text(edits.failure ?? "") }
        .confirmationDialog(texts.t("settings.delete.question", deleting?.name ?? ""), isPresented: isPresent($deleting), presenting: deleting) { target in
            Button(texts.t("settings.delete"), role: .destructive) { delete(target.id) }
        }
    }

    private var sidebar: some View {
        List(selection: $page) {
            HStack {
                Label(texts.t("settings.general"), systemImage: "gearshape")
                unsavedMark(edits.problems[.interval] ?? edits.problems[.threshold])
            }
            .tag(Page.general)
            Label(texts.t("settings.alerts"), systemImage: "bell.badge").tag(Page.alerts)
            Section(texts.t("settings.targets")) {
                ForEach(targets) { target in
                    HStack {
                        Label {
                            Text(target.name)
                        } icon: {
                            Image(nsImage: CubeIcon.image(model.health(of: target), size: 16))
                        }
                        .opacity(target.enabled ? 1 : 0.5)
                        unsavedMark(edits.problems[.target(target.id)])
                    }
                    .tag(Page.target(target.id))
                    .contextMenu {
                        Button(texts.t(target.enabled ? "settings.turnOff" : "settings.turnOn")) { edits.change(target.id) { $0.enabled.toggle() } }
                        Button(texts.t("settings.delete"), role: .destructive) { deleting = target }
                    }
                }
                .onMove { from, to in edits.change { $0.targets.move(fromOffsets: from, toOffset: to) } }
                if page == .newTarget || edits.newTarget != nil {
                    Label(texts.t("settings.new"), systemImage: "plus.circle.dashed")
                        .tag(Page.newTarget)
                        .contextMenu { Button(texts.t("settings.discard"), role: .destructive, action: discard) }
                }
            }
        }
        .listStyle(.sidebar)
        .onDeleteCommand { if case .target(let id) = page { deleting = targets.first { $0.id == id } } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { page = .newTarget } label: {
                Label(texts.t("settings.add"), systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general, nil:
            GeneralPane(model: model, edits: edits).navigationTitle(texts.t("settings.general"))
        case .alerts:
            AlertsPane(model: model, edits: edits).navigationTitle(texts.t("settings.alerts"))
        case .newTarget:
            TargetPane(model: model, edits: edits, target: nil, onAdd: { if let id = edits.add() { page = .target(id) } }, onDelete: discard)
                .navigationTitle(texts.t("settings.new"))
        case .target(let id):
            if let target = targets.first(where: { $0.id == id }) {
                TargetPane(model: model, edits: edits, target: target, onDelete: { deleting = target })
                    .id(id)
                    .navigationTitle(target.name)
            } else {
                // The target is gone, for example after an import.
                GeneralPane(model: model, edits: edits).navigationTitle(texts.t("settings.general"))
            }
        }
    }

    /// Marks a page with an edit that could not be saved.
    @ViewBuilder private func unsavedMark(_ problem: String?) -> some View {
        if let problem {
            Spacer()
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .help(texts.t("settings.unsaved", problem))
                .accessibilityLabel(texts.t("settings.unsaved", problem))
        }
    }

    private func discard() {
        edits.newTarget = nil
        if page == .newTarget { page = .general }
    }

    private func delete(_ id: UUID) {
        guard let index = targets.firstIndex(where: { $0.id == id }), edits.change({ $0.targets.remove(at: index) }) else { return }
        edits.revert(id)
        guard page == .target(id) else { return }
        page = targets.isEmpty ? .general : .target(targets[min(index, targets.count - 1)].id)
    }
}

/// "Saved" for a moment after every change.
private struct SavedMark: View {
    let count: Int
    @State private var isShown = false
    @State private var seen: Int
    @Environment(\.accessibilityReduceMotion) private var isStill

    init(count: Int) {
        self.count = count
        _seen = State(initialValue: count)
    }

    var body: some View {
        Label {
            Text(Texts.shared.t("settings.saved"))
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(.separator) }
        .padding(.bottom, 16)
        .opacity(isShown ? 1 : 0)
        .offset(y: isShown || isStill ? 0 : 8)
        .animation(.easeOut(duration: 0.2), value: isShown)
        .allowsHitTesting(false)
        .accessibilityHidden(!isShown)
        .task(id: count) {
            guard count != seen else { return }
            seen = count
            isShown = true
            AccessibilityNotification.Announcement(Texts.shared.t("settings.saved")).post()
            // A newer change cancels this wait and starts its own.
            guard (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            isShown = false
        }
    }
}

extension AppModel {
    func cell(of target: Target) -> Cell? {
        engine.isPaused ? nil : engine.latest.first { $0.targetID == target.id }
    }

    func health(of target: Target) -> Health? { cell(of: target)?.outcome.health }
}

extension View {
    /// Shared look of the panes: grouped rows on the plain window background.
    func settingsForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 8, for: .scrollContent)
    }
}

/// Turns an optional into the flag that dialogs need.
@MainActor func isPresent<T: Sendable>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}
