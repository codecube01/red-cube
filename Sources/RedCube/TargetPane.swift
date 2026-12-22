import RedCubeCore
import SwiftUI

/// One target. An existing one is saved on Return or when a field loses the focus, a new one with a button.
struct TargetPane: View {
    let model: AppModel
    let edits: SettingsEdits
    /// `nil` for a target that is not added yet.
    let target: Target?
    var onAdd: () -> Void = {}
    /// Also drops a new target.
    let onDelete: () -> Void

    @FocusState private var focus: Field?
    private let texts = Texts.shared

    private enum Field { case name, source, proxy }

    private var draft: TargetDraft { target.map(edits.draft) ?? edits.newTarget ?? TargetDraft() }

    private func binding<T>(_ path: WritableKeyPath<TargetDraft, T>) -> Binding<T> {
        Binding(get: { draft[keyPath: path] }, set: { value in
            var draft = draft
            draft[keyPath: path] = value
            if let target { edits.edit(target, draft) } else { edits.newTarget = draft == TargetDraft() ? nil : draft }
        })
    }

    private var problem: String? {
        if let target { return edits.problems[.target(target.id)] }
        guard let draft = edits.newTarget else { return nil }
        do { _ = try draft.target(); return nil } catch { return texts.error(error) }
    }

    var body: some View {
        Form {
            if let target { Section { status(target) } }
            Section {
                TextField(texts.t("settings.name"), text: binding(\.name), prompt: Text(verbatim: "git")).focused($focus, equals: .name)
                Picker(texts.t("settings.kind"), selection: binding(\.kind)) {
                    Text(texts.t("settings.kind.url")).tag(TargetDraft.Kind.url)
                    Text(texts.t("settings.kind.hosts")).tag(TargetDraft.Kind.hosts)
                    Text(texts.t("settings.kind.command")).tag(TargetDraft.Kind.command)
                }
                source
                TextField(texts.t("settings.proxy"), text: binding(\.proxy), prompt: Text(texts.t("settings.proxy.none"))).focused($focus, equals: .proxy)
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
        .onSubmit { target == nil ? onAdd() : edits.commit() }
        .onChange(of: focus) { edits.commit() }
        .onAppear { if target == nil { focus = .name } }
        .onDisappear { edits.commit() }
    }

    private func status(_ target: Target) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: CubeIcon.image(model.health(of: target), size: 32)).accessibilityHidden(true)
            Text(texts.state(model, target)).font(.headline).lineLimit(2)
            Spacer()
            Toggle(texts.t("settings.enabled"), isOn: Binding(get: { target.enabled }, set: { on in edits.change(target.id) { $0.enabled = on } }))
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var source: some View {
        switch draft.kind {
        case .url:
            TextField(texts.t("settings.url"), text: binding(\.url), prompt: Text(verbatim: "https://example.com")).focused($focus, equals: .source)
        case .hosts:
            VStack(alignment: .leading, spacing: 6) {
                Text(texts.t("settings.hosts"))
                TextEditor(text: binding(\.hosts))
                    .font(.system(.body, design: .monospaced))
                    .multilineTextAlignment(.leading)
                    .scrollContentBackground(.hidden)
                    .padding(.leading, -5)
                    .frame(height: 110)
                    .focused($focus, equals: .source)
                    .accessibilityLabel(texts.t("settings.hosts"))
            }
        case .command:
            TextField(texts.t("settings.command"), text: binding(\.command), prompt: Text(verbatim: "/usr/local/bin/list-hosts")).focused($focus, equals: .source)
        }
    }

    private var hasFooter: Bool {
        target == nil || draft.kind != .url || problem != nil
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem {
                HStack(alignment: .firstTextBaseline) {
                    Label(target == nil ? problem : texts.t("settings.unsaved", problem), systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    Spacer()
                    if let target { Button(texts.t("settings.revert")) { edits.revert(target.id) } }
                }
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
                HStack {
                    Spacer()
                    Button(texts.t("settings.cancel"), action: onDelete)
                    Button(texts.t("settings.add"), action: onAdd)
                        .buttonStyle(.borderedProminent)
                        .disabled(edits.newTarget == nil || problem != nil)
                }
                .padding(.top, 8)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
