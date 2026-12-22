import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

@MainActor private final class SilentNotifier: Notifier {
    var onClick: (() -> Void)?
    func requestPermission() async {}
    func isAllowed() async -> Bool { true }
    func send(_ alert: Texts.Alert) {}
}

@MainActor func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    if let view = view as? T { return [view] }
    return view.subviews.flatMap { views(type, in: $0) }
}

/// The real settings window, far off screen and without the focus.
@MainActor @Suite(.serialized) final class SettingsWindowTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)")
    let model: AppModel
    let controller: SettingsWindowController
    var window: NSWindow!

    init() throws {
        let store = ConfigStore(directory: dir)
        try store.save(Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [
            Target(name: "aa", kind: .url("https://a.example.com")), Target(name: "bb", kind: .url("https://b.example.com")),
        ]))
        model = try AppModel(store: store, runner: ProcessRunner(), notifier: SilentNotifier())
        model.engine.pause()
        controller = SettingsWindowController(model: model)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    private func open(_ page: SettingsView.Page) {
        window = controller.make(page: page)
        window.setFrameAutosaveName("")
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
    }

    private func type(_ text: String, over old: String) async throws {
        var field: NSTextField?
        for _ in 0..<200 where field == nil {
            try await Task.sleep(for: .milliseconds(10))
            field = views(NSTextField.self, in: window.contentView!).first { $0.isEditable && $0.stringValue == old }
        }
        let found = try #require(field)
        window.makeFirstResponder(found)
        let editor = try #require(found.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test func closingSavesTheTarget() async throws {
        open(.target(model.engine.config.targets[0].id))
        try await type("xx", over: "aa")
        #expect(model.engine.config.targets[0].name == "aa")
        window.close()
        #expect(model.engine.config.targets.map(\.name) == ["xx", "bb"])
    }

    @Test func closingSavesTheInterval() async throws {
        open(.general)
        try await type("60", over: "10")
        window.close()
        #expect(model.engine.config.intervalSeconds == 60)
    }

    @Test func closingDoesNotUndoOtherChanges() async throws {
        let id = model.engine.config.targets[0].id
        open(.target(id))
        try await type("xx", over: "aa")
        var config = model.engine.config
        config.targets[0].enabled = false
        try model.save(config)
        controller.commit()
        #expect(model.engine.config.targets[0].name == "xx")
        #expect(!model.engine.config.targets[0].enabled)

        try await type("yy", over: "xx")
        config = model.engine.config
        config.targets.removeFirst()
        try model.save(config)
        window.close()
        #expect(model.engine.config.targets.map(\.name) == ["bb"])
    }

    /// Rows: general, alerts, the header, then the targets.
    private func select(row: Int) async throws {
        let table = try #require(views(NSTableView.self, in: window.contentView!).first)
        table.selectRowIndexes([row], byExtendingSelection: false)
        try await Task.sleep(for: .milliseconds(300))
    }

    private var fields: [String] {
        views(NSTextField.self, in: window.contentView!).filter(\.isEditable).map(\.stringValue)
    }

    @Test func wrongNumberWaitsOnItsPage() async throws {
        open(.general)
        try await type("3", over: "10")
        try await select(row: 1)
        try await select(row: 0)
        #expect(fields == ["3", "1500"])
        #expect(model.engine.config.intervalSeconds == 10)
    }

    @Test func wrongTargetWaitsOnItsPage() async throws {
        open(.target(model.engine.config.targets[0].id))
        try await type("xx", over: "aa")
        try await type("a.example.com", over: "https://a.example.com")
        try await select(row: 4)
        #expect(fields.first == "bb")
        try await select(row: 3)
        #expect(fields.prefix(2).contains("a.example.com"))
    }

    @Test func newTargetWaitsOnItsPage() async throws {
        open(.newTarget)
        try await type("cc", over: "")
        try await select(row: 0)
        try await select(row: 5)
        #expect(fields.first == "cc")
        #expect(model.engine.config.targets.count == 2)
    }

    @Test func savedCountGrowsOnlyWithSavedChanges() {
        let edits = controller.edits
        let target = model.engine.config.targets[0]
        edits.commit()
        edits.type("3", in: .interval)
        edits.commit()
        #expect(edits.savedCount == 0)
        #expect(edits.problems[.interval] != nil)
        edits.type("30", in: .interval)
        #expect(edits.problems.isEmpty)
        var draft = edits.draft(of: target)
        draft.name = " aa "
        edits.edit(target, draft)
        edits.commit()
        #expect(edits.savedCount == 1)
        #expect(model.engine.config.intervalSeconds == 30)
        #expect(edits.draft(of: target).name == "aa")
        edits.change(target.id) { $0.enabled = false }
        #expect(edits.savedCount == 2)
    }

    @Test func newTargetStaysWhenItCannotBeWritten() throws {
        let edits = controller.edits
        var draft = TargetDraft()
        draft.name = "cc"
        draft.url = "https://c.example.com"
        edits.newTarget = draft
        try FileManager.default.removeItem(at: dir)
        try Data().write(to: dir)
        #expect(edits.add() == nil)
        #expect(edits.failure != nil)
        #expect(edits.newTarget == draft)
        try FileManager.default.removeItem(at: dir)
        #expect(edits.add() != nil)
        #expect(edits.newTarget == nil)
        #expect(model.engine.config.targets.map(\.name) == ["aa", "bb", "cc"])
    }
}
