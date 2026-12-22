import AppKit
import Observation
import RedCubeCore

@MainActor enum HistoryHeader {
    struct Line { let name: String; let since: String }
    private static let limit = 6

    /// Red targets with the time they went down; a long list ends with "and N more".
    static func lines(cells: [Cell], downSince: [UUID: Date], texts: Texts) -> [Line] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm"
        let all = cells.compactMap { cell in
            downSince[cell.targetID].map {
                Line(name: texts.t("history.down", cell.name), since: texts.t("history.since", format.string(from: $0)))
            }
        }
        guard all.count > limit else { return all }
        return all.prefix(limit - 1) + [Line(name: texts.t("history.more", all.count - limit + 1), since: "")]
    }
}

/// The popover: what is down, the last hour of rounds and the buttons.
@MainActor final class HistoryViewController: NSViewController {
    private let engine: Engine
    private let onSettings: () -> Void
    private let texts = Texts.shared
    private let table = HistoryTable(texts: .shared)
    private let header = NSStackView()
    private let pause = NSButton()
    private var isShown = false
    /// Every opening starts a new observation; the number keeps older ones from piling up.
    private var observation = 0

    init(engine: Engine, onSettings: @escaping () -> Void) {
        self.engine = engine
        self.onSettings = onSettings
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 4
        header.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 8, right: 12)

        let settings = NSButton(title: texts.t("history.settings"), target: self, action: #selector(openSettings))
        let quit = NSButton(title: texts.t("history.quit"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        pause.target = self
        pause.action = #selector(togglePause)
        for button in [pause, settings, quit] { button.bezelStyle = .accessoryBarAction }
        let footer = NSStackView()
        footer.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 8, right: 10)
        footer.setViews([pause, settings], in: .leading)
        footer.setViews([quit], in: .trailing)

        let lines = [NSBox(), NSBox()]
        lines.forEach { $0.boxType = .separator }
        let stack = NSStackView(views: [header, lines[0], table.scrollView, lines[1], footer])
        stack.orientation = .vertical
        stack.spacing = 0
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        table.scrollView.setContentHuggingPriority(.init(1), for: .vertical)
        table.scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        view = stack
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isShown = true
        refresh()
        preferredContentSize = NSSize(width: min(max(table.contentWidth + 16, 380), 900), height: 380)
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        isShown = false
    }

    private func refresh() {
        observation += 1
        let mine = observation
        withObservationTracking {
            showHeader()
            pause.title = texts.t(engine.isPaused ? "history.resume" : "history.pause")
            table.update(engine.history.rounds)
        } onChange: { [weak self] in
            Task { @MainActor in
                // A closed popover does no work; it catches up when it opens again.
                guard let self, self.isShown, self.observation == mine else { return }
                self.refresh()
            }
        }
    }

    private func showHeader() {
        header.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let down = engine.isPaused ? [] : HistoryHeader.lines(cells: engine.latest, downSince: engine.policy.downSince, texts: texts)
        if down.isEmpty {
            // Yellow and violet are not outages: the header names only what is down.
            let upText = engine.latest.isEmpty || engine.isPaused ? texts.summary(engine) : texts.t("status.allUp")
            header.addArrangedSubview(line(upText, "", engine.iconHealth == nil ? nil : .green))
        }
        for item in down { header.addArrangedSubview(line(item.name, item.since, .red)) }
    }

    private func line(_ text: String, _ since: String, _ health: Health?) -> NSView {
        let dot = NSTextField(labelWithString: "●")
        dot.textColor = CubeIcon.color(health)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let time = NSTextField(labelWithString: since)
        time.textColor = .secondaryLabelColor
        let row = NSStackView(views: [dot, label, time])
        row.spacing = 6
        return row
    }

    @objc private func togglePause() { engine.isPaused ? engine.resume() : engine.pause() }
    @objc private func openSettings() { onSettings() }
}
