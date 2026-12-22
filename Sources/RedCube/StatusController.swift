import AppKit
import Observation
import RedCubeCore

@MainActor final class StatusController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let popover = NSPopover()

    init(model: AppModel, onSettings: @escaping () -> Void) {
        self.model = model
        super.init()
        popover.behavior = .transient
        popover.contentViewController = HistoryViewController(engine: model.engine) { [popover] in
            popover.close()
            onSettings()
        }
        item.button?.target = self
        item.button?.action = #selector(toggle)
        refresh()
    }

    func showHistory() {
        guard let button = item.button, !popover.isShown else { return }
        // Without this the popover of a Dock-less app does not get the keyboard or close on an outside click.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Where an alert window of this size belongs. The icon may be hidden by a full-screen app or the notch.
    func alertFrame(_ size: NSSize) -> NSRect {
        let window = item.button?.window
        let icon = window.flatMap { $0.occlusionState.contains(.visible) && $0.screen != nil ? $0.frame : nil }
        let screen = (icon == nil ? nil : window?.screen) ?? NSScreen.main
        return AlertPopup.frame(size: size, icon: icon, visible: screen?.visibleFrame ?? .zero)
    }

    @objc private func toggle() {
        popover.isShown ? popover.close() : showHistory()
    }

    private func refresh() {
        withObservationTracking {
            item.button?.image = CubeIcon.image(model.engine.iconHealth)
            let summary = Texts.shared.summary(model.engine)
            item.button?.toolTip = summary
            item.button?.setAccessibilityLabel("RedCube: \(summary)")
        } onChange: { [weak self] in
            // The value is still old inside onChange.
            Task { @MainActor in self?.refresh() }
        }
    }
}
