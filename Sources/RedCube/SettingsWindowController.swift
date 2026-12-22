import AppKit
import SwiftUI

/// Edits that are typed but not saved yet. Neither closing the window nor quitting takes the focus
/// from a field, so the window controller asks for them itself.
@MainActor final class PendingEdits {
    private var commits: [AnyHashable: () -> Void] = [:]
    subscript(key: AnyHashable) -> (() -> Void)? {
        get { commits[key] }
        set { commits[key] = newValue }
    }
    func commit() { for commit in Array(commits.values) { commit() } }
}

@MainActor final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let edits = PendingEdits()
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    @objc func show() {
        let window = self.window ?? make()
        self.window = window
        NSApp.comeForward()
        window.makeKeyAndOrderFront(nil)
        // If the system still keeps another app active, the window must at least not open behind it.
        window.orderFrontRegardless()
    }

    /// Saves what is typed in the open page, if it is valid.
    func commit() { edits.commit() }

    func windowWillClose(_ notification: Notification) { commit() }

    func make(page: SettingsView.Page = .general) -> NSWindow {
        // The full-size content has to be there from the start: macOS 26 draws the glass sidebar only then.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model, edits: edits, page: page))
        window.delegate = self
        window.setContentSize(NSSize(width: 680, height: 460))
        window.contentMinSize = NSSize(width: 600, height: 400)
        window.center()
        window.setFrameAutosaveName("Settings")
        return window
    }
}

extension NSApplication {
    /// The plain `activate()` only asks, and macOS refuses it to an app that lives in the menu bar.
    func comeForward() { activate(ignoringOtherApps: true) }
}
