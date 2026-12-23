import AppKit
import Observation
import RedCubeCore

@MainActor enum HistoryHeader {
    struct Line { let name: String; let since: String }
    private static let limit = 3

    /// Red targets with the time they went down; a long list ends with "and N more".
    static func lines(cells: [Cell], downSince: [UUID: Date], texts: Texts) -> [Line] {
        let all = cells.compactMap { cell in
            downSince[cell.targetID].map {
                Line(name: texts.t("history.down", cell.name), since: texts.since($0))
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
    let strips = HistoryStrips(texts: .shared)
    private let cube = NSImageView()
    let header = NSStackView()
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

        // The insets of a centered row give way to a header taller than the cube.
        header.topAnchor.constraint(greaterThanOrEqualTo: top.topAnchor, constant: 16).isActive = true
        header.bottomAnchor.constraint(lessThanOrEqualTo: top.bottomAnchor, constant: -12).isActive = true

        pause.target = self
        pause.action = #selector(togglePause)
        style(pause)
        let settings = button(texts.t("history.settings"), "gearshape", #selector(openSettings))
        let quit = button(texts.t("history.quit"), nil, #selector(quitApp))
        let footer = NSStackView()
        footer.spacing = 4
        footer.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        footer.setViews([pause, settings], in: .leading)
        footer.setViews([quit], in: .trailing)

        let line = NSBox()
        line.boxType = .separator
        let stack = NSStackView(views: [top, strips, line, footer])
        stack.orientation = .vertical
        stack.spacing = 0
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        strips.setContentHuggingPriority(.required, for: .vertical)
        strips.setContentCompressionResistancePriority(.required, for: .vertical)
        stack.widthAnchor.constraint(equalToConstant: HistoryStrips.width).isActive = true
        view = stack
    }

    private func button(_ title: String, _ symbol: String?, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        style(button)
        return button
    }

    private func style(_ button: NSButton) {
        button.bezelStyle = .accessoryBarAction
        button.showsBorderOnlyWhileMouseInside = true
        button.imagePosition = .imageLeading
        button.contentTintColor = .secondaryLabelColor
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isShown = true
        // Opened again, often from an alert: the newest rounds matter, not the old place.
        refresh()
        strips.scrollToNewest()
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
            pause.image = NSImage(systemSymbolName: engine.isPaused ? "play.fill" : "pause.fill", accessibilityDescription: nil)
            strips.update(engine.history.rounds)
            preferredContentSize = view.fittingSize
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
