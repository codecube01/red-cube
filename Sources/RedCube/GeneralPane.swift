import AppKit
import RedCubeCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPane: View {
    let model: AppModel
    let edits: SettingsEdits
    @State private var login = SMAppService.mainApp.status
    @State private var commands: CommandList?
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
                NumberRow(edits: edits, field: .interval, title: texts.t("settings.interval"), unit: texts.t("unit.seconds"))
                NumberRow(edits: edits, field: .threshold, title: texts.t("settings.threshold"), unit: texts.t("unit.ms"))
            }
            Section {
                Toggle(texts.t("settings.login"), isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: { setLogin($0) }))
                if login == .requiresApproval {
                    Notice(text: texts.t("settings.login.approve"), button: texts.t("settings.openSystem")) { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle(texts.t("settings.checkOnLaunch"), isOn: Binding(
                    get: { model.engine.config.checkOnLaunch }, set: { on in edits.change { $0.checkOnLaunch = on } }
                ))
            }
            if let updater = model.updater {
                Section {
                    Toggle(texts.t("settings.update.auto"), isOn: Binding(
                        get: { model.engine.config.autoUpdate }, set: { on in edits.change { $0.autoUpdate = on } }
                    ))
                    UpdateRow(updater: updater, isAutomatic: model.engine.config.autoUpdate)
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
                    edits.attempt { try model.confirmImport() }
                    commands = nil
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func setLogin(_ on: Bool) {
        edits.attempt { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        login = SMAppService.mainApp.status
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // What is still typed belongs to the settings that the import replaces.
        edits.commit()
        do {
            let data = try Data(contentsOf: url)
            switch try model.importConfig(data) {
            case .applied: edits.attempt {}
            case .needsConfirmation(let items): commands = CommandList(items: items)
            }
        } catch {
            edits.failure = texts.error(error)
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "red-cube.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        edits.commit()
        do {
            try ConfigStore.encode(model.engine.config).write(to: url, options: .atomic)
        } catch {
            edits.failure = texts.error(error)
        }
    }
}

private struct UpdateRow: View {
    let updater: Updater
    let isAutomatic: Bool
    private let texts = Texts.shared

    var body: some View {
        LabeledContent {
            if case .ready = updater.phase {
                Button(texts.t("settings.update.install")) { updater.install() }
            } else {
                Button(texts.t("settings.update.check")) { Task { await updater.check(byUser: true) } }
                    .disabled(updater.phase == .checking)
            }
        } label: {
            Text(texts.t("settings.update.version", "\(updater.version)"))
            if let status { Text(status) }
        }
    }

    private var status: String? {
        switch updater.phase {
        case .idle: nil
        case .checking: texts.t("settings.update.checking")
        case .current: texts.t("settings.update.current")
        case .ready(let version): texts.t(isAutomatic ? "settings.update.waiting" : "settings.update.ready", version)
        case .failed: texts.t("settings.update.failed")
        }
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
    let edits: SettingsEdits
    let field: SettingsEdits.Field
    let title: String
    let unit: String
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField(title, text: Binding(get: { edits.number(field) }, set: { edits.type($0, in: field) }))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 72)
                    .focused($isFocused)
                    .onSubmit { edits.commit() }
                Text(unit).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
            }
        } label: {
            Text(title)
            if let problem = edits.problems[field] { Text(Texts.shared.t("settings.unsaved", problem)).foregroundStyle(.red) }
        }
        .onChange(of: isFocused) { if !isFocused { edits.commit() } }
        .onDisappear { edits.commit() }
    }
}
