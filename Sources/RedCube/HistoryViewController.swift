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
    let table = HistoryTable(texts: .shared)
    private let cube = NSImageView()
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
        cube.setContentHuggingPriority(.required, for: .horizontal)
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 3
        let top = NSStackView(views: [cube, header])
        top.spacing = 10
        top.edgeInsets = NSEdgeInsets(top: 16, left: 14, bottom: 12, right: 16)

        let settings = button(#selector(openSettings))
        settings.title = texts.t("history.settings")
        let quit = button(#selector(quitApp))
        quit.title = texts.t("history.quit")
        pause.target = self
        pause.action = #selector(togglePause)
        style(pause)
        let footer = NSStackView()
        footer.spacing = 16
        footer.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 12, right: 16)
        footer.setViews([pause, settings], in: .leading)
        footer.setViews([quit], in: .trailing)

        let stack = NSStackView(views: [top, table.scrollView, footer])
        stack.orientation = .vertical
        stack.spacing = 0
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        table.scrollView.setContentHuggingPriority(.init(1), for: .vertical)
        table.scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        view = stack
    }

    private func button(_ action: Selector) -> NSButton {
        let button = NSButton(title: "", target: self, action: action)
        style(button)
        return button
    }

    private func style(_ button: NSButton) {
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.font = .systemFont(ofSize: 12)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isShown = true
        // Opened again, often from an alert: the newest rounds matter, not the old place.
        table.scrollToTop()
        refresh()
        preferredContentSize = NSSize(width: min(max(table.contentWidth + 14, 340), 900), height: 380)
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
        cube.image = CubeIcon.image(engine.iconHealth, size: 28)
        header.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let down = engine.isPaused ? [] : HistoryHeader.lines(cells: engine.latest, downSince: engine.policy.downSince, texts: texts)
        for item in down { header.addArrangedSubview(line(item.name, item.since)) }
        guard down.isEmpty else { return }
        let summary = texts.summary(engine)
        guard engine.iconHealth != nil, engine.iconHealth != .green else { return header.addArrangedSubview(line(summary, "")) }
        // Slow or partial targets are not outages, but the violet or yellow cube needs an explanation.
        header.addArrangedSubview(line(texts.t("status.allUp"), ""))
        header.addArrangedSubview(line("", summary.replacingOccurrences(of: "\n", with: ", ")))
    }

    private func line(_ text: String, _ detail: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        let more = NSTextField(labelWithString: detail)
        more.font = .systemFont(ofSize: 11)
        more.textColor = .secondaryLabelColor
        for field in [label, more] {
            field.lineBreakMode = .byTruncatingTail
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let row = NSStackView(views: [label, more].filter { !$0.stringValue.isEmpty })
        row.alignment = .firstBaseline
        row.spacing = 6
        return row
    }

    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func togglePause() { engine.isPaused ? engine.resume() : engine.pause() }
    @objc private func openSettings() { onSettings() }
}
