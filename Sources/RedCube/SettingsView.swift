import RedCubeCore
import SwiftUI

/// Sidebar with two panes and all targets, details on the right. Every change applies at once.
struct SettingsView: View {
    enum Page: Hashable { case general, alerts, target(UUID), newTarget }

    let model: AppModel
    let edits: PendingEdits
    @State var page: Page? = .general
    @State private var failure: String?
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
        }
        .navigationSplitViewStyle(.balanced)
        .alert(texts.t("settings.failed"), isPresented: isPresent($failure)) {} message: { Text(failure ?? "") }
        .confirmationDialog(texts.t("settings.delete.question", deleting?.name ?? ""), isPresented: isPresent($deleting), presenting: deleting) { target in
            Button(texts.t("settings.delete"), role: .destructive) { delete(target.id) }
        }
    }

    private var sidebar: some View {
        List(selection: $page) {
            Label(texts.t("settings.general"), systemImage: "gearshape").tag(Page.general)
            Label(texts.t("settings.alerts"), systemImage: "bell.badge").tag(Page.alerts)
            Section(texts.t("settings.targets")) {
                ForEach(targets) { target in
                    Label {
                        Text(target.name)
                    } icon: {
                        Image(nsImage: CubeIcon.image(model.health(of: target), size: 16))
                    }
                    .opacity(target.enabled ? 1 : 0.5)
                    .tag(Page.target(target.id))
                    .contextMenu {
                        Button(texts.t(target.enabled ? "settings.turnOff" : "settings.turnOn")) { setEnabled(target.id, !target.enabled) }
                        Button(texts.t("settings.delete"), role: .destructive) { deleting = target }
                    }
                }
                .onMove { from, to in change { $0.move(fromOffsets: from, toOffset: to) } }
                if page == .newTarget {
                    Label(texts.t("settings.new"), systemImage: "plus.circle.dashed").tag(Page.newTarget)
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
            AlertsPane(model: model).navigationTitle(texts.t("settings.alerts"))
        case .newTarget:
            TargetPane(model: model, edits: edits, target: nil) { new in
                change { $0.append(new) }
                page = .target(new.id)
            }
            .navigationTitle(texts.t("settings.new"))
        case .target(let id):
            if let target = targets.first(where: { $0.id == id }) {
                TargetPane(model: model, edits: edits, target: target, onSave: { new in replace(id, new) }, onEnable: { setEnabled(id, $0) }, onDelete: { deleting = target })
                    .id(id)
                    .navigationTitle(target.name)
            } else {
                // The target is gone, for example after an import.
                GeneralPane(model: model, edits: edits).navigationTitle(texts.t("settings.general"))
            }
        }
    }

    private func replace(_ id: UUID, _ new: Target) {
        change { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            list[index] = new
        }
    }

    private func setEnabled(_ id: UUID, _ enabled: Bool) {
        change { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            list[index].enabled = enabled
        }
    }

    private func delete(_ id: UUID) {
        guard let index = targets.firstIndex(where: { $0.id == id }) else { return }
        change { $0.remove(at: index) }
        guard page == .target(id) else { return }
        page = targets.isEmpty ? .general : .target(targets[min(index, targets.count - 1)].id)
    }

    private func change(_ edit: (inout [Target]) -> Void) {
        var config = model.engine.config
        edit(&config.targets)
        do { try model.save(config) } catch { failure = texts.error(error) }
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
