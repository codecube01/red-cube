import AppKit
import RedCubeCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPane: View {
    let model: AppModel
    let edits: PendingEdits
    @State private var login = SMAppService.mainApp.status
    @State private var commands: CommandList?
    @State private var failure: String?
    private let texts = Texts.shared

    private struct CommandList: Identifiable {
        let id = UUID()
        let items: [String]
    }

    var body: some View {
        Form {
            if let backup = model.corruptBackup {
                Section { Notice(text: texts.t("settings.corrupt", backup.lastPathComponent)) }
            }
            Section {
                NumberRow(edits: edits, title: texts.t("settings.interval"), unit: texts.t("unit.seconds"), value: model.engine.config.intervalSeconds) { value in
                    change { $0.intervalSeconds = value }
                }
                NumberRow(edits: edits, title: texts.t("settings.threshold"), unit: texts.t("unit.ms"), value: model.engine.config.slowThresholdMs) { value in
                    change { $0.slowThresholdMs = value }
                }
            }
            Section {
                Toggle(texts.t("settings.login"), isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: { setLogin($0) }))
                if login == .requiresApproval {
                    Notice(text: texts.t("settings.login.approve"), button: texts.t("settings.openSystem")) { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                LabeledContent(texts.t("settings.file")) {
                    HStack(spacing: 8) {
                        Button(texts.t("settings.import"), action: importFile)
                        Button(texts.t("settings.export"), action: exportFile)
                    }
                }
            } footer: {
                Text(texts.t("settings.file.hint")).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .settingsForm()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login = SMAppService.mainApp.status }
        .sheet(item: $commands, onDismiss: model.cancelImport) { confirmation($0.items) }
        .alert(texts.t("settings.failed"), isPresented: isPresent($failure)) {} message: { Text(failure ?? "") }
    }

    private func confirmation(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(texts.t("settings.import.title")).font(.headline)
            Text(texts.t("settings.import.text")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.offset) { Text(verbatim: $1).textSelection(.enabled) }
                }
                .font(.system(.callout, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            .frame(height: 160)
            HStack {
                Spacer()
                Button(texts.t("settings.cancel"), role: .cancel) { commands = nil }.keyboardShortcut(.cancelAction)
                // No default shortcut: running foreign commands should take a deliberate click.
                Button(texts.t("settings.import.confirm")) {
                    attempt { try model.confirmImport() }
                    commands = nil
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    /// Returns the reason when the value is not accepted.
    private func change(_ edit: (inout Config) -> Void) -> String? {
        var config = model.engine.config
        edit(&config)
        do { try model.save(config); return nil } catch { return texts.error(error) }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = texts.error(error) }
    }

    private func setLogin(_ on: Bool) {
        attempt { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        login = SMAppService.mainApp.status
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt {
            if case .needsConfirmation(let items) = try model.importConfig(Data(contentsOf: url)) { commands = CommandList(items: items) }
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "red-cube.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt { try ConfigStore.encode(model.engine.config).write(to: url, options: .atomic) }
    }
}

struct Notice: View {
    let text: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(text, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
            Spacer()
            if let button { Button(button, action: action) }
        }
    }
}

/// A number that applies on Return or when the field loses the focus.
private struct NumberRow: View {
    let edits: PendingEdits
    let title: String
    let unit: String
    let value: Int
    let onCommit: (Int) -> String?
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField(title, text: $text)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 72)
                    .focused($isFocused)
                    .onSubmit(commit)
                Text(unit).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
            }
        } label: {
            Text(title)
            if let problem { Text(problem).foregroundStyle(.red) }
        }
        .onChange(of: value, initial: true) {
            text = String(value)
            // Registered again with every value: a view keeps the one it was made with.
            edits[title] = commit
        }
        .onChange(of: isFocused) { if !isFocused { commit() } }
        .onDisappear {
            commit()
            edits[title] = nil
        }
    }

    private func commit() {
        guard text != String(value) else { return problem = nil }
        problem = onCommit(Int(text.trimmingCharacters(in: .whitespaces)) ?? 0)
    }
}
