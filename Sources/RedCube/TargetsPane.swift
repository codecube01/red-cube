import RedCubeCore
import SwiftUI

struct TargetsPane: View {
    let model: AppModel
    @State private var selection: UUID?
    @State private var form: FormRequest?
    @State private var deleting: Target?
    @State private var failure: String?
    private let texts = Texts.shared

    private struct FormRequest: Identifiable {
        let id = UUID()
        let target: Target?
    }

    private var targets: [Target] { model.engine.config.targets }
    private var selected: Target? { targets.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(targets) { target in
                    TargetRow(target: target, health: health(of: target), problem: problem(of: target)) { enabled in
                        change { $0[index(target)].enabled = enabled }
                    }
                }
                .onMove { from, to in change { $0.move(fromOffsets: from, toOffset: to) } }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let target = targets.first(where: { ids.contains($0.id) }) {
                    Button(texts.t("settings.edit")) { form = FormRequest(target: target) }
                    Button(texts.t("settings.delete"), role: .destructive) { deleting = target }
                }
            } primaryAction: { ids in
                form = targets.first { ids.contains($0.id) }.map { FormRequest(target: $0) }
            }
            .overlay {
                if targets.isEmpty { Text(texts.t("status.noTargets")).foregroundStyle(.secondary) }
            }
            HStack(spacing: 14) {
                iconButton("plus", "settings.add") { form = FormRequest(target: nil) }
                iconButton("minus", "settings.delete") { deleting = selected }.disabled(selected == nil)
                iconButton("pencil", "settings.edit") { form = selected.map { FormRequest(target: $0) } }.disabled(selected == nil)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 460, height: 360)
        .sheet(item: $form) { request in
            TargetForm(target: request.target) { new in save(new, replacing: request.target) }
        }
        .confirmationDialog(texts.t("settings.delete.question", deleting?.name ?? ""), isPresented: isPresent($deleting), presenting: deleting) { target in
            Button(texts.t("settings.delete"), role: .destructive) { change { $0.remove(at: index(target)) } }
        }
        .alert(texts.t("settings.failed"), isPresented: isPresent($failure)) {} message: { Text(failure ?? "") }
    }

    private func iconButton(_ symbol: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16, height: 16).contentShape(.rect) }
            .buttonStyle(.borderless)
            .help(texts.t(key))
            .accessibilityLabel(texts.t(key))
    }

    private func index(_ target: Target) -> Int { targets.firstIndex { $0.id == target.id }! }

    private func health(of target: Target) -> Health? {
        model.engine.isPaused ? nil : model.engine.latest.first { $0.targetID == target.id }?.outcome.health
    }

    private func problem(of target: Target) -> String? {
        model.engine.commandErrors[target.id].map(texts.commandError)
    }

    private func save(_ new: Target, replacing old: Target?) {
        change { list in
            // The target may have been replaced by an import while the form was open.
            if let old, let index = list.firstIndex(where: { $0.id == old.id }) { list[index] = new } else { list.append(new) }
        }
    }

    private func change(_ edit: (inout [Target]) -> Void) {
        var config = model.engine.config
        edit(&config.targets)
        do { try model.save(config) } catch { failure = texts.error(error) }
    }
}

private struct TargetRow: View {
    let target: Target
    let health: Health?
    let problem: String?
    let onToggle: @MainActor (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: CubeIcon.image(health, size: 20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.name)
                Text(problem ?? source)
                    .font(.caption)
                    .foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
            Toggle(target.name, isOn: Binding(get: { target.enabled }, set: { onToggle($0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.vertical, 5)
        .opacity(target.enabled ? 1 : 0.55)
    }

    private var source: String {
        switch target.kind {
        case .url(let url): url
        case .hosts(let hosts): hosts.joined(separator: ", ")
        case .command(let command): command
        }
    }
}

struct TargetForm: View {
    let isNew: Bool
    let onSave: (Target) -> Void
    @State private var draft: TargetDraft
    @State private var touched = false
    @Environment(\.dismiss) private var dismiss
    private let texts = Texts.shared

    init(target: Target?, onSave: @escaping (Target) -> Void) {
        isNew = target == nil
        self.onSave = onSave
        _draft = State(initialValue: target.map(TargetDraft.init) ?? TargetDraft())
    }

    private var result: Result<Target, any Error> { Result { try draft.target() } }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField(texts.t("settings.name"), text: $draft.name)
                    Picker(texts.t("settings.kind"), selection: $draft.kind) {
                        Text(texts.t("settings.kind.url")).tag(TargetDraft.Kind.url)
                        Text(texts.t("settings.kind.hosts")).tag(TargetDraft.Kind.hosts)
                        Text(texts.t("settings.kind.command")).tag(TargetDraft.Kind.command)
                    }
                    source
                    TextField(texts.t("settings.proxy"), text: $draft.proxy, prompt: Text(verbatim: "socks5h://127.0.0.1:1080"))
                } footer: {
                    Text(message).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button(texts.t("settings.cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(texts.t(isNew ? "settings.add" : "settings.save")) {
                    guard case .success(let target) = result else { return }
                    onSave(target)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled((try? result.get()) == nil)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: draft.name + draft.url + draft.hosts + draft.command + draft.proxy) { touched = true }
    }

    @ViewBuilder private var source: some View {
        switch draft.kind {
        case .url:
            TextField(texts.t("settings.url"), text: $draft.url, prompt: Text(verbatim: "https://example.com"))
        case .hosts:
            VStack(alignment: .leading, spacing: 6) {
                Text(texts.t("settings.hosts"))
                TextEditor(text: $draft.hosts)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
                    .accessibilityLabel(texts.t("settings.hosts"))
            }
        case .command:
            TextField(texts.t("settings.command"), text: $draft.command, prompt: Text(verbatim: "/usr/local/bin/list-hosts"))
        }
    }

    /// The first problem once the user has typed something, otherwise a hint.
    private var message: String {
        if touched, case .failure(let error) = result { return texts.error(error) }
        return draft.kind == .command ? texts.t("settings.command.hint") : " "
    }
}

/// Turns an optional into the flag that dialogs need.
@MainActor func isPresent<T: Sendable>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}
