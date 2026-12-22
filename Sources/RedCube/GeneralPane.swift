import AppKit
import RedCubeCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPane: View {
    let model: AppModel
    @State private var interval = ""
    @State private var threshold = ""
    @State private var login = SMAppService.mainApp.status
    @State private var allowed = true
    @State private var commands: CommandList?
    @State private var failure: String?
    private let texts = Texts.shared

    private struct CommandList: Identifiable {
        let id = UUID()
        let items: [String]
    }

    private var edited: Config {
        var config = model.engine.config
        config.intervalSeconds = Int(interval) ?? 0
        config.slowThresholdMs = Int(threshold) ?? 0
        return config
    }

    private var problem: String? {
        do { try edited.validate(); return nil } catch { return texts.error(error) }
    }

    private var isChanged: Bool {
        interval != String(model.engine.config.intervalSeconds) || threshold != String(model.engine.config.slowThresholdMs)
    }

    var body: some View {
        Form {
            if !allowed {
                notice(texts.t("settings.denied"), button: "settings.openSystem") {
                    open("com.apple.Notifications-Settings.extension?id=\(RedCubeCore.bundleID)")
                }
            }
            if let backup = model.corruptBackup {
                notice(texts.t("settings.corrupt", backup.lastPathComponent), button: nil) {}
            }
            Section {
                TextField(texts.t("settings.interval"), text: $interval)
                TextField(texts.t("settings.threshold"), text: $threshold)
                if isChanged {
                    HStack {
                        Text(problem ?? "").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(texts.t("settings.apply")) {
                            attempt {
                                try model.save(edited)
                                reload()
                            }
                        }
                            .keyboardShortcut(.defaultAction)
                            .disabled(problem != nil)
                    }
                }
            }
            Section {
                Picker(texts.t("settings.alerts"), selection: Binding(get: { model.engine.config.alertStyle }, set: { setAlertStyle($0) })) {
                    Text(texts.t("settings.alerts.popup")).tag(AlertStyle.popup)
                    Text(texts.t("settings.alerts.system")).tag(AlertStyle.system)
                }
                HStack {
                    Spacer()
                    Button(texts.t("settings.alerts.try")) {
                        model.notifier.send(.init(title: texts.t("alert.sample.title"), body: texts.t("alert.sample.body"), health: .red))
                    }
                }
            }
            Section {
                Toggle(texts.t("settings.login"), isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: { setLogin($0) }))
                if login == .requiresApproval {
                    notice(texts.t("settings.login.approve"), button: "settings.openSystem") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                HStack {
                    Button(texts.t("settings.import"), action: importFile)
                    Button(texts.t("settings.export"), action: exportFile)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in checkSystem() }
        .sheet(item: $commands, onDismiss: model.cancelImport) { list in confirmation(list.items) }
        .alert(texts.t("settings.failed"), isPresented: isPresent($failure)) {} message: { Text(failure ?? "") }
    }

    private func notice(_ text: String, button: String?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
            if let button { Button(texts.t(button), action: action) }
        }
    }

    private func confirmation(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(texts.t("settings.import.title")).font(.headline)
            Text(texts.t("settings.import.text")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.offset) { Text(verbatim: $1).textSelection(.enabled) }
                }
                .font(.system(size: 12, design: .monospaced))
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
                    attempt {
                        try model.confirmImport()
                        reload()
                    }
                    commands = nil
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func reload() {
        interval = String(model.engine.config.intervalSeconds)
        threshold = String(model.engine.config.slowThresholdMs)
        checkSystem()
    }

    private func checkSystem() {
        login = SMAppService.mainApp.status
        Task { allowed = await model.notifier.isAllowed() }
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            failure = texts.error(error)
        }
    }

    private func setAlertStyle(_ style: AlertStyle) {
        var config = model.engine.config
        config.alertStyle = style
        attempt { try model.save(config) }
        model.notifier.requestPermission()
        checkSystem()
    }

    private func setLogin(_ on: Bool) {
        attempt { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        login = SMAppService.mainApp.status
    }

    private func open(_ pane: String) {
        URL(string: "x-apple.systempreferences:\(pane)").map { _ = NSWorkspace.shared.open($0) }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt {
            if case .needsConfirmation(let items) = try model.importConfig(Data(contentsOf: url)) {
                commands = CommandList(items: items)
            } else {
                reload()
            }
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
