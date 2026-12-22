import AppKit
import RedCubeCore
import SwiftUI

struct AlertsPane: View {
    let model: AppModel
    let edits: SettingsEdits
    @State private var isAllowed = true
    private let texts = Texts.shared

    var body: some View {
        Form {
            Section {
                Picker(selection: Binding(get: { model.engine.config.alertStyle }, set: { set($0) })) {
                    option("settings.alerts.popup", "settings.alerts.popup.hint").tag(AlertStyle.popup)
                    option("settings.alerts.system", "settings.alerts.system.hint").tag(AlertStyle.system)
                } label: {
                    Text(texts.t("settings.alerts.how"))
                }
                .pickerStyle(.radioGroup)
                if !isAllowed {
                    Notice(text: texts.t("settings.denied"), button: texts.t("settings.openSystem")) {
                        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(RedCubeCore.bundleID)")
                            .map { _ = NSWorkspace.shared.open($0) }
                    }
                }
            }
            Section {
                LabeledContent(texts.t("settings.alerts.sample")) {
                    Button(texts.t("settings.alerts.try")) {
                        model.notifier.send(.init(title: texts.t("alert.sample.title"), body: texts.t("alert.sample.body"), health: .red))
                    }
                }
            }
        }
        .settingsForm()
        .task { await check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
    }

    private func option(_ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(texts.t(title))
            Text(texts.t(hint)).font(.callout).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }

    private func check() async { isAllowed = await model.notifier.isAllowed() }

    private func set(_ style: AlertStyle) {
        edits.change { $0.alertStyle = style }
        Task {
            // The old answer until the person has replied would be a false warning.
            await model.notifier.requestPermission()
            await check()
        }
    }
}
