import AppKit
import RedCubeCore

/// A small window that drops from the cube. It never takes the focus and closes by itself.
@MainActor final class AlertPopup: Notifier {
    var onClick: (() -> Void)?
    let panel: NSPanel = PopupPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private(set) var alerts: [Texts.Alert] = []

    private static let limit = 3
    private let lifetime: Duration
    private let playsSound: Bool
    private let place: (NSSize) -> NSRect
    private let rows = NSStackView()
    private var closing: Task<Void, Never>?
    private var isHeld = false

    init(lifetime: Duration = .seconds(10), playsSound: Bool = true, place: @escaping (NSSize) -> NSRect) {
        self.lifetime = lifetime
        self.playsSound = playsSound
        self.place = place
        panel.level = .statusBar
        // Also over full-screen apps, where the menu bar and the cube are hidden.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 12
        rows.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 18)
        let background = PopupBackground(popup: self)
        rows.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: background.topAnchor), rows.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: background.leadingAnchor), rows.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            rows.widthAnchor.constraint(greaterThanOrEqualToConstant: 220), rows.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
        ])
        panel.contentView = background
    }

    /// Centered under the icon; without a visible icon, in the top right corner.
    static func frame(size: NSSize, icon: NSRect?, visible: NSRect) -> NSRect {
        guard let icon else {
            return NSRect(x: visible.maxX - size.width - 12, y: visible.maxY - size.height - 12, width: size.width, height: size.height)
        }
        let x = min(max(icon.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        return NSRect(x: x, y: icon.minY - 6 - size.height, width: size.width, height: size.height)
    }

    func requestPermission() {}
    func isAllowed() async -> Bool { true }

    func send(_ alert: Texts.Alert) {
        alerts = (alerts + [alert]).suffix(Self.limit)
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        alerts.forEach { rows.addArrangedSubview(row($0)) }
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let frame = place(content.fittingSize)
        if panel.isVisible {
            panel.setFrame(frame, display: true)
        } else {
            appear(at: frame)
        }
        panel.invalidateShadow()
        if playsSound, alert.health == .red { NSSound(named: "Funk")?.play() }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: [alert.title, alert.body].filter { !$0.isEmpty }.joined(separator: ", "),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        scheduleClose()
    }

    /// The pointer is over the window: keep it open.
    func hold() {
        isHeld = true
        closing?.cancel()
    }

    func release() {
        isHeld = false
        scheduleClose()
    }

    func click() {
        close()
        onClick?()
    }

    func close() {
        closing?.cancel()
        isHeld = false
        alerts = []
        panel.orderOut(nil)
    }

    private func scheduleClose() {
        closing?.cancel()
        guard !isHeld, !alerts.isEmpty else { return }
        closing = Task { [weak self, lifetime] in
            try? await Task.sleep(for: lifetime)
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    private func appear(at frame: NSRect) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(still ? frame : frame.offsetBy(dx: 0, dy: 10), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func row(_ alert: Texts.Alert) -> NSView {
        let cube = NSImageView(image: CubeIcon.image(alert.health, size: 28))
        cube.setContentHuggingPriority(.required, for: .horizontal)
        let title = NSTextField(labelWithString: alert.title)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let body = NSTextField(wrappingLabelWithString: alert.body)
        body.font = .systemFont(ofSize: 11)
        body.textColor = .secondaryLabelColor
        body.isSelectable = false
        body.maximumNumberOfLines = 3
        body.preferredMaxLayoutWidth = 280
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let text = NSStackView(views: alert.body.isEmpty ? [title] : [title, body])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [cube, text])
        row.spacing = 10
        return row
    }
}

private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PopupBackground: NSVisualEffectView {
    private weak var popup: AlertPopup?

    init(popup: AlertPopup) {
        self.popup = popup
        super.init(frame: .zero)
        material = .popover
        state = .active
        blendingMode = .behindWindow
        // A mask, unlike a layer radius, also shapes the window shadow.
        let radius: CGFloat = 16
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        maskImage = mask
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityRole(.button)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { popup?.hold() }
    override func mouseExited(with event: NSEvent) { popup?.release() }
    override func mouseUp(with event: NSEvent) { popup?.click() }
    override func accessibilityPerformPress() -> Bool {
        popup?.click()
        return true
    }
}

/// Sends every alert the way the settings say at that moment.
@MainActor final class AlertRouter: Notifier {
    var onClick: (() -> Void)?
    private let popup: any Notifier
    private let system: any Notifier
    private let style: () -> AlertStyle
    private var current: any Notifier { style() == .popup ? popup : system }

    init(popup: any Notifier, system: any Notifier, style: @escaping () -> AlertStyle) {
        self.popup = popup
        self.system = system
        self.style = style
        for channel in [popup, system] { channel.onClick = { [weak self] in self?.onClick?() } }
    }

    func requestPermission() { current.requestPermission() }
    func isAllowed() async -> Bool { await current.isAllowed() }
    func send(_ alert: Texts.Alert) { current.send(alert) }
}
