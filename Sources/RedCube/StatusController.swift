import AppKit
import Observation
import RedCubeCore

@MainActor final class StatusController: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let popover = NSPopover()
    /// Tells when the history opens and closes.
    private let onHistory: (Bool) -> Void

    init(model: AppModel, onHistory: @escaping (Bool) -> Void, onSettings: @escaping () -> Void) {
        self.model = model
        self.onHistory = onHistory
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = HistoryViewController(engine: model.engine) { [popover] in
            popover.close()
            onSettings()
        }
        item.button?.target = self
        item.button?.action = #selector(toggle)
        refresh()
    }

    var isHistoryShown: Bool { popover.isShown }

    func showHistory() {
        guard let button = item.button, !popover.isShown else { return }
        // Without this the popover of a Dock-less app does not get the keyboard or close on an outside click.
        NSApp.comeForward()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Where an alert window of this size belongs.
    func alertFrame(_ size: NSSize) -> NSRect {
        let window = item.button?.window
        let screen = window?.screen ?? NSScreen.main
        let icon = window.flatMap { window in
            screen.flatMap { AlertPopup.visibleIcon(window.frame, screen: $0.frame, usable: $0.visibleFrame) }
        }
        return AlertPopup.frame(size: size, icon: icon, visible: screen?.visibleFrame ?? .zero)
    }

    func popoverWillShow(_ notification: Notification) { onHistory(true) }
    func popoverDidClose(_ notification: Notification) { onHistory(false) }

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
