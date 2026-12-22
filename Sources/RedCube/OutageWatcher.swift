import Observation
import RedCubeCore

/// Keeps the outage row of the popup equal to what is down right now.
@MainActor final class OutageWatcher {
    private let engine: Engine
    private let popup: AlertPopup
    private let texts: Texts

    init(engine: Engine, popup: AlertPopup, texts: Texts) {
        self.engine = engine
        self.popup = popup
        self.texts = texts
        refresh()
    }

    private func refresh() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            // The values are still old inside onChange.
            Task { @MainActor in self?.refresh() }
        }
    }

    private func update() {
        let down = engine.latest.filter { $0.outcome.health == .red }
        if engine.isPaused || engine.config.alertStyle != .popup {
            popup.showOutage(nil)
        } else if !down.isEmpty {
            var alert = texts.alert(.down(down))
            alert.time = down.compactMap { engine.policy.downSince[$0.targetID] }.min().map(texts.since)
            popup.showOutage(alert)
        } else if !engine.latest.isEmpty || engine.policy.downSince.isEmpty {
            popup.showOutage(nil)
        }
        // Otherwise results are on their way, for example after a wake-up: keep what is shown.
    }
}
