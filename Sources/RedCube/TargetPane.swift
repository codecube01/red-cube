import RedCubeCore
import SwiftUI

/// One target. An existing one is saved on Return or when a field loses the focus, a new one with a button.
struct TargetPane: View {
    let model: AppModel
    let edits: PendingEdits
    let target: Target?
    let onSave: (Target) -> Void
    var onEnable: @MainActor (Bool) -> Void = { _ in }
    var onDelete: () -> Void = {}

    @State private var draft: TargetDraft
    @State private var isTouched = false
    @FocusState private var focus: Field?
    private let texts = Texts.shared

    private enum Field { case name, source, proxy }

    init(model: AppModel, edits: PendingEdits, target: Target?, onSave: @escaping (Target) -> Void,
         onEnable: @escaping @MainActor (Bool) -> Void = { _ in }, onDelete: @escaping () -> Void = {}) {
        self.model = model
        self.edits = edits
        self.target = target
        self.onSave = onSave
        self.onEnable = onEnable
        self.onDelete = onDelete
        _draft = State(initialValue: target.map(TargetDraft.init) ?? TargetDraft())
    }

    private var problem: String? {
        do { _ = try draft.target(); return nil } catch { return texts.error(error) }
    }

    var body: some View {
        Form {
            if let target { Section { status(target) } }
            Section {
                TextField(texts.t("settings.name"), text: $draft.name, prompt: Text(verbatim: "git")).focused($focus, equals: .name)
                Picker(texts.t("settings.kind"), selection: $draft.kind) {
                    Text(texts.t("settings.kind.url")).tag(TargetDraft.Kind.url)
                    Text(texts.t("settings.kind.hosts")).tag(TargetDraft.Kind.hosts)
                    Text(texts.t("settings.kind.command")).tag(TargetDraft.Kind.command)
                }
                source
                TextField(texts.t("settings.proxy"), text: $draft.proxy, prompt: Text(texts.t("settings.proxy.none"))).focused($focus, equals: .proxy)
            } footer: {
                if hasFooter { footer }
            }
            if target != nil {
                Section {
                    Button(texts.t("settings.deleteTarget"), role: .destructive) { onDelete() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
                }
            }
        }
        .settingsForm()
        .onSubmit(commit)
        .onChange(of: focus) { if target != nil { commit() } }
        .onChange(of: draft) { isTouched = true }
        .onChange(of: draft.kind) { if target != nil { commit() } }
        .onAppear {
            if let target { edits[target.id] = commit } else { focus = .name }
        }
        .onDisappear {
            guard let target else { return }
            commit()
            edits[target.id] = nil
        }
    }

    private func status(_ target: Target) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: CubeIcon.image(model.health(of: target), size: 32)).accessibilityHidden(true)
            Text(texts.state(model, target)).font(.headline).lineLimit(2)
            Spacer()
            Toggle(texts.t("settings.enabled"), isOn: Binding(get: { target.enabled }, set: { onEnable($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var source: some View {
        switch draft.kind {
        case .url:
            TextField(texts.t("settings.url"), text: $draft.url, prompt: Text(verbatim: "https://example.com")).focused($focus, equals: .source)
        case .hosts:
            VStack(alignment: .leading, spacing: 6) {
                Text(texts.t("settings.hosts"))
                TextEditor(text: $draft.hosts)
                    .font(.system(.body, design: .monospaced))
                    .multilineTextAlignment(.leading)
                    .scrollContentBackground(.hidden)
                    .padding(.leading, -5)
                    .frame(height: 110)
                    .focused($focus, equals: .source)
                    .accessibilityLabel(texts.t("settings.hosts"))
            }
        case .command:
            TextField(texts.t("settings.command"), text: $draft.command, prompt: Text(verbatim: "/usr/local/bin/list-hosts")).focused($focus, equals: .source)
        }
    }

    private var hasFooter: Bool {
        target == nil || draft.kind != .url || (isTouched && problem != nil)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isTouched, let problem {
                Label(target == nil ? problem : texts.t("settings.unsaved", problem), systemImage: "exclamationmark.circle").foregroundStyle(.red)
            }
            if let error = target.flatMap({ model.engine.commandErrors[$0.id] }) {
                Label(texts.commandError(error), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            switch draft.kind {
            case .url: EmptyView()
            case .hosts: Text(texts.t("settings.hosts.hint"))
            case .command: Text(texts.t("settings.command.hint"))
            }
            if target == nil {
                Button(texts.t("settings.add"), action: commit)
                    .buttonStyle(.borderedProminent)
                    .disabled(problem != nil)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 8)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commit() {
        guard var new = try? draft.target() else { return }
        if let id = target?.id {
            // This may run late: the target can be gone, and its switch is saved on its own.
            guard let target = model.engine.config.targets.first(where: { $0.id == id }) else { return }
            new = Target(id: target.id, name: new.name, enabled: target.enabled, kind: new.kind, proxy: new.proxy)
            guard !new.sameContent(as: target) else { return }
        }
        onSave(new)
    }
}
