import AppKit
import SwiftUI

@MainActor final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    let edits: SettingsEdits
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
        edits = SettingsEdits(model: model)
    }

    @objc func show() {
        let window = self.window ?? make()
        self.window = window
        NSApp.comeForward()
        window.makeKeyAndOrderFront(nil)
        // If the system still keeps another app active, the window must at least not open behind it.
        window.orderFrontRegardless()
    }

    /// Open, or closed over an edit that could not be saved and would be lost.
    var isInUse: Bool { window?.isVisible == true || edits.hasUnsaved }

    /// Neither closing the window nor quitting takes the focus from a field, so both come here.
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
