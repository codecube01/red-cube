import AppKit
import SwiftUI

@MainActor final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show() {
        let window = self.window ?? make()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let texts = Texts.shared
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        // Each pane reports its own height and the window follows, as in system settings windows.
        let panes: [(String, String, NSViewController)] = [
            (texts.t("settings.targets"), "cube", NSHostingController(rootView: TargetsPane(model: model))),
            (texts.t("settings.general"), "gearshape", NSHostingController(rootView: GeneralPane(model: model))),
        ]
        for (title, symbol, controller) in panes {
            controller.title = title
            let item = NSTabViewItem(viewController: controller)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
