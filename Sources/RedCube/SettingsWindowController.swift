import AppKit
import SwiftUI

@MainActor final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    @objc func show() {
        let window = self.window ?? make()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func make(page: SettingsView.Page = .general) -> NSWindow {
        // The full-size content has to be there from the start: macOS 26 draws the glass sidebar only then.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model, page: page))
        window.setContentSize(NSSize(width: 680, height: 460))
        window.contentMinSize = NSSize(width: 600, height: 400)
        window.center()
        window.setFrameAutosaveName("Settings")
        return window
    }
}
