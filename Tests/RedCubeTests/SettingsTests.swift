import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

@MainActor private final class SilentNotifier: Notifier {
    var onClick: (() -> Void)?
    func requestPermission() {}
    func isAllowed() async -> Bool { true }
    func send(title: String, body: String) {}
}

@Suite struct TargetDraftTests {
    @Test func everyKindSurvivesEditing() throws {
        let targets = [
            Target(name: "a", kind: .url("https://ya.ru"), proxy: "http://127.0.0.1:1"),
            Target(name: "b", enabled: false, kind: .hosts(["a.example.com", "b.example.com"])),
            Target(name: "c", kind: .command("/bin/echo x")),
        ]
        for target in targets { #expect(try TargetDraft(target).target().sameContent(as: target)) }
    }

    @Test func cleansInput() throws {
        var draft = TargetDraft()
        draft.name = " ya \n"
        draft.url = " https://ya.ru "
        draft.proxy = "  "
        #expect(try draft.target().sameContent(as: Target(name: "ya", kind: .url("https://ya.ru"))))
        draft.kind = .hosts
        draft.hosts = "a.example.com\n\n a.example.com \r\nb.example.com"
        #expect(try draft.target().kind == .hosts(["a.example.com", "b.example.com"]))
    }

    @Test func reportsErrors() {
        var draft = TargetDraft()
        #expect(throws: ConfigError.emptyName) { try draft.target() }
        draft.name = "a"
        draft.url = "ya.ru"
        #expect(throws: ConfigError.badURL("ya.ru")) { try draft.target() }
        draft.kind = .command
        #expect(throws: ConfigError.noHosts) { try draft.target() }
    }
}

@MainActor @Suite final class AppModelTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: dir) }

    private func model() throws -> AppModel {
        try AppModel(store: ConfigStore(directory: dir), runner: ProcessRunner(), notifier: SilentNotifier())
    }

    @Test func savingUpdatesFileAndEngine() throws {
        let model = try model()
        model.engine.pause()
        var config = model.engine.config
        config.intervalSeconds = 77
        try model.save(config)
        #expect(model.engine.config.intervalSeconds == 77)
        #expect(try model.store.load().config.intervalSeconds == 77)
    }

    @Test func failedWriteKeepsRunningConfig() throws {
        let model = try model()
        model.engine.pause()
        // A file in place of the folder makes the write fail.
        try Data().write(to: dir)
        var config = model.engine.config
        config.intervalSeconds = 77
        #expect(throws: (any Error).self) { try model.save(config) }
        #expect(model.engine.config.intervalSeconds == 10)
    }

    @Test func invalidConfigIsNotSaved() throws {
        let model = try model()
        var config = model.engine.config
        config.intervalSeconds = 1
        #expect(throws: ConfigError.badInterval) { try model.save(config) }
        #expect(!FileManager.default.fileExists(atPath: model.store.file.path))
    }

    @Test func importWithCommandsWaitsForConfirmation() throws {
        let model = try model()
        model.engine.pause()
        var config = Config.default
        config.targets = [Target(name: "g", kind: .command("touch x")), Target(name: "off", enabled: false, kind: .command("touch y"))]
        let data = try ConfigStore.encode(config)
        #expect(try model.importConfig(data) == .needsConfirmation(commands: ["touch x", "touch y"]))
        #expect(model.engine.config.targets.map(\.name) == ["ya", "fb"])
        try model.confirmImport()
        #expect(model.engine.config.targets.map(\.name) == ["g", "off"])
        #expect(throws: ConfigError.malformed) { try model.confirmImport() }
    }

    @Test func cancelledImportLeavesNothing() throws {
        let model = try model()
        model.engine.pause()
        var config = Config.default
        config.targets = [Target(name: "g", kind: .command("touch x"))]
        _ = try model.importConfig(try ConfigStore.encode(config))
        model.cancelImport()
        #expect(throws: ConfigError.malformed) { try model.confirmImport() }
        #expect(model.engine.config.targets.map(\.name) == ["ya", "fb"])
    }

    @Test func importWithoutCommandsAppliesAtOnce() throws {
        let model = try model()
        model.engine.pause()
        var config = Config.default
        config.slowThresholdMs = 900
        #expect(try model.importConfig(try ConfigStore.encode(config)) == .applied)
        #expect(model.engine.config.slowThresholdMs == 900)
        #expect(throws: ConfigError.malformed) { try model.importConfig(Data("{".utf8)) }
    }
}

@MainActor @Suite struct MainMenuTests {
    @Test func editShortcutsExist() throws {
        let menu = MainMenu.make(texts: .shared)
        let items = menu.items.compactMap(\.submenu).flatMap(\.items)
        let expected: [(String, Selector)] = [
            ("x", #selector(NSText.cut(_:))), ("c", #selector(NSText.copy(_:))), ("v", #selector(NSText.paste(_:))),
            ("a", #selector(NSText.selectAll(_:))), ("w", #selector(NSWindow.performClose(_:))), ("z", Selector(("undo:"))),
        ]
        for (key, action) in expected {
            #expect(items.contains { $0.keyEquivalent == key && $0.action == action && $0.keyEquivalentModifierMask == .command }, "\(key)")
        }
    }
}
