import AppKit
import Foundation
import SwiftUI
import Testing
@testable import RedCube
@testable import RedCubeCore

@MainActor private final class QuietNotifier: Notifier {
    var onClick: (() -> Void)?
    func requestPermission() {}
    func isAllowed() async -> Bool { true }
    func send(_ alert: Texts.Alert) {}
}

/// Not a check: set REDCUBE_SHEETS=<folder> to render every window in both themes with sample data.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["REDCUBE_SHEETS"] != nil)) struct WindowSheets {
    private let language = ProcessInfo.processInfo.environment["REDCUBE_SHEETS_LANG"] ?? "ru"
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["REDCUBE_SHEETS"] ?? "/tmp")

    private func save(_ controller: NSViewController, _ name: String, size: NSSize) async throws {
        for (theme, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let window = NSWindow(contentViewController: controller)
            window.isReleasedWhenClosed = false
            window.styleMask = [.titled]
            window.appearance = NSAppearance(named: appearance)
            window.setContentSize(size)
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.orderBack(nil)
            try await Task.sleep(for: .milliseconds(400))
            let view = try #require(window.contentView)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            window.appearance?.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                NSColor.windowBackgroundColor.setFill()
                view.bounds.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(theme).png"))
            window.orderOut(nil)
            window.contentViewController = nil
        }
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
        let history = HistoryViewController(engine: model.engine) {}
        try await save(history, "history", size: NSSize(width: 460, height: 380))
        try await save(NSHostingController(rootView: TargetsPane(model: model)), "targets", size: NSSize(width: 460, height: 360))
        try await save(NSHostingController(rootView: GeneralPane(model: model)), "general", size: NSSize(width: 460, height: 340))
        try await save(NSHostingController(rootView: TargetForm(target: model.engine.config.targets[3]) { _ in }), "form", size: NSSize(width: 440, height: 330))
        model.engine.stop()
        let popup = AlertPopup(playsSound: false) { NSRect(origin: NSPoint(x: -20000, y: -20000), size: $0) }
        popup.send(.init(title: texts.t("alert.down.one", "git"), body: ">10s", health: .red, isOutage: true))
        popup.send(.init(title: texts.t("alert.up.one", "ya"), body: "", health: .green))
        let controller = NSViewController()
        controller.view = try #require(popup.panel.contentView)
        try await save(controller, "popup", size: popup.panel.frame.size)
        popup.dismiss()
    }
}
