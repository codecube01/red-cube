import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

@MainActor private final class QuietNotifier: Notifier {
    var onClick: (() -> Void)?
    func requestPermission() async {}
    func isAllowed() async -> Bool { true }
    func send(_ alert: Texts.Alert) {}
}

/// Not a check: set REDCUBE_SHEETS=<folder> to render every window in both themes with sample data.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["REDCUBE_SHEETS"] != nil)) struct WindowSheets {
    private let language = ProcessInfo.processInfo.environment["REDCUBE_SHEETS_LANG"] ?? "ru"
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["REDCUBE_SHEETS"] ?? "/tmp")

    /// Asks the window server for the picture: glass and sidebars do not draw into a bitmap.
    private func save(_ window: NSWindow, _ name: String, themes: [String] = ["dark", "light"]) async throws {
        for theme in themes {
            let appearance = theme == "dark" ? NSAppearance.Name.darkAqua : .aqua
            window.appearance = NSAppearance(named: appearance)
            // Below the wallpaper: on a screen, as the capture needs, but out of sight.
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            window.setFrameOrigin(NSPoint(x: 100, y: 100))
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(400))
            let file = folder.appending(path: "\(name)-\(theme).png").path
            let tool = try Process.run(URL(filePath: "/usr/sbin/screencapture"), arguments: ["-x", "-o", "-l", "\(window.windowNumber)", file])
            while tool.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        }
        window.orderOut(nil)
    }

    @Test func render() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        try store.save(Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [
            Target(name: "ya", kind: .url("https://ya.ru")),
            Target(name: "fb", kind: .url("https://www.facebook.com")),
            Target(name: "grp", kind: .hosts((1...19).map { "host\($0).example.com" })),
            Target(name: "git", kind: .url("https://git.example.com"), proxy: "socks5h://127.0.0.1:1080"),
            Target(name: "old", enabled: false, kind: .url("https://old.example.com")),
        ]))
        nonisolated(unsafe) var clock = Date(timeIntervalSince1970: 1_798_000_000)
        nonisolated(unsafe) var step = 0
        let deps = EngineDeps(
            curl: { url, _ in
                let i = await MainActor.run { step }
                let failed: Int32 = url.contains("git") && i > 36 || url.contains("host") && i % 13 == 6 && url.count % 2 == 0 ? 28 : 0
                let ms = url.contains("facebook") ? (i % 17 == 9 ? 1720 : 330 + i * 7 % 60) : url.contains("ya.ru") ? 110 + i * 5 % 40 : 190 + i * 3 % 50
                return HostResult(host: url, httpCode: failed == 0 ? 200 : 0, ms: ms, exitCode: failed, viaProxy: false)
            },
            command: { _ in ProcessResult(exitCode: 1, stdout: "", timedOut: false) },
            sleep: { _ in
                let done = await MainActor.run { step += 1; clock += 10; return step > 40 }
                if done { try await Task.sleep(for: .seconds(600)) }
            },
            now: { clock }
        )
        let model = try AppModel(store: store, runner: ProcessRunner(), notifier: QuietNotifier(), deps: deps)
        model.engine.start()
        while step <= 40 { try await Task.sleep(for: .milliseconds(5)) }
        let texts = Texts(bundle: try #require(Bundle(url: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Resources/\(language).lproj"))))
        Texts.shared = texts
        model.updater = Updater(version: AppVersion("0.2.0")!, feed: .init(url: URL(filePath: "/none"), key: Data()), app: folder,
                                runner: ProcessRunner(), host: .init(isAutomatic: { true }, isQuiet: { false }, restart: { _ in }))
        let settings = SettingsWindowController(model: model)
        let targets = model.engine.config.targets
        for (page, name) in [(SettingsView.Page.general, "general"), (.alerts, "alerts"), (.target(targets[3].id), "target"),
                             (.target(targets[2].id), "group"), (.newTarget, "new")] {
            try await save(settings.make(page: page), name)
        }
        let window = settings.make(page: .target(targets[0].id))
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        settings.edits.type("3", in: .interval)
        var draft = settings.edits.draft(of: targets[0])
        draft.url = "ya.ru"
        settings.edits.edit(targets[0], draft)
        settings.edits.commit()
        settings.edits.change(targets[1].id) { $0.name = "facebook" }
        try await save(window, "unsaved")
        settings.edits.change(targets[1].id) { $0.name = targets[1].name }
        let list = HistoryViewController(engine: model.engine) {}
        let history = NSWindow(contentViewController: list)
        history.isReleasedWhenClosed = false
        history.styleMask = [.titled, .fullSizeContentView]
        history.titlebarAppearsTransparent = true
        history.titleVisibility = .hidden
        try await save(history, "history")
        history.orderFrontRegardless()
        list.strips.point(at: 9, row: 2)
        try await save(history, "history-pointed")
        let popup = AlertPopup(playsSound: false) { NSRect(origin: NSPoint(x: 100, y: 100), size: $0) }
        popup.panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        popup.send(.init(title: texts.t("alert.down.one", "git"), body: ">10s", health: .red, isOutage: true, time: texts.since(clock)))
        popup.send(.init(title: texts.t("alert.up.one", "ya"), body: "", health: .green))
        try await save(popup.panel, "popup")
        popup.dismiss()
        model.engine.stop()
    }

    /// The history and the alert with one to ten targets, with a few and with all of them down.
    @Test(arguments: [false, true]) func counts(isAll: Bool) async throws {
        let texts = Texts(bundle: try #require(Bundle(url: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Resources/\(language).lproj"))))
        Texts.shared = texts
        let names = ["google", "ya", "facebook", "git", "admin-panel production", "api", "grp", "billing.example.com", "docs", "status"]
        let codes: [Int32] = [28, 7, 0, 6]
        for count in 1...10 {
            nonisolated(unsafe) var clock = Date(timeIntervalSince1970: 1_798_000_000)
            nonisolated(unsafe) var step = 0
            let targets = names.prefix(count).enumerated().map { i, name in
                Target(name: name, kind: name == "grp" ? .hosts((1...19).map { "h\($0).t\(i).example.com" }) : .url("https://t\(i).example.com"))
            }
            let deps = EngineDeps(
                curl: { url, _ in
                    let round = await MainActor.run { step }
                    let i = Int(url.split(separator: ".").first { $0.contains("t") && $0.last!.isNumber }!.filter(\.isNumber)) ?? 0
                    let isDown = round > 32 && (isAll || i % 4 == 1)
                    let code = isDown ? codes[i % 4] : 0
                    return HostResult(host: url, httpCode: isDown ? (code == 0 ? 502 : 0) : 200, ms: 90 + i * 137 + round * 7 % 40, exitCode: code, viaProxy: false)
                },
                command: { _ in ProcessResult(exitCode: 1, stdout: "", timedOut: false) },
                sleep: { _ in
                    let done = await MainActor.run { step += 1; clock += 10; return step > 40 }
                    if done { try await Task.sleep(for: .seconds(600)) }
                },
                now: { clock }
            )
            let engine = Engine(config: Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: targets), deps: deps)
            engine.start()
            while step <= 40 { try await Task.sleep(for: .milliseconds(5)) }
            let name = "\(isAll ? "all" : "few")-\(count)"
            let list = HistoryViewController(engine: engine) {}
            let window = NSWindow(contentViewController: list)
            window.isReleasedWhenClosed = false
            window.styleMask = [.borderless]
            window.setContentSize(list.preferredContentSize)
            try await save(window, "count-history-\(name)", themes: ["dark"])
            let popup = AlertPopup(playsSound: false) { NSRect(origin: NSPoint(x: 100, y: 100), size: $0) }
            popup.panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            let watcher = OutageWatcher(engine: engine, popup: popup, texts: texts)
            if popup.panel.isVisible { try await save(popup.panel, "count-alert-\(name)", themes: ["dark"]) }
            withExtendedLifetime(watcher) { popup.dismiss() }
            engine.stop()
        }
    }
}
