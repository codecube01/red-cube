import AppKit
import Observation
import RedCubeCore

@MainActor final class StatusController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        refresh()
    }

    func showHistory() {}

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
