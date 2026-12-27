import AppKit
import RedCubeCore

/// A small window that drops from the cube and never takes the focus.
/// The outage row stays until everything is back; other rows leave by themselves.
@MainActor final class AlertPopup: Notifier {
    var onClick: (() -> Void)?
    let panel: NSPanel = PopupPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)

    /// Set while the history is open: it takes the same place and says the same.
    var isSuppressed = false { didSet { if isSuppressed != oldValue { render() } } }
    var rows: [Texts.Alert] { [outage].compactMap { $0 } + notices }

    private static let noticeLimit = 2
    /// Like a system banner: the size does not jump with the text.
    private static let width: CGFloat = 320
    private var outage: Texts.Alert?
    private var notices: [Texts.Alert] = []
    private(set) var isDismissed = false
    private var isHeld = false { didSet { showCross() } }
    private var times: [NSTextField] = []
    private var cross: NSButton?
    private var closing: Task<Void, Never>?
    private let lifetime: Duration
    private let playsSound: Bool
    private let place: (NSSize) -> NSRect
    private let stack = NSStackView()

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

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        let background = PopupBackground(popup: self, content: stack)
        panel.contentView = background
        cross = background.cross
    }

    /// Centered under the icon; without a visible icon, in the top right corner.
    static func frame(size: NSSize, icon: NSRect?, visible: NSRect) -> NSRect {
        guard let icon else {
            return NSRect(x: visible.maxX - size.width - 12, y: visible.maxY - size.height - 12, width: size.width, height: size.height)
        }
        let x = min(max(icon.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        return NSRect(x: x, y: icon.minY - 6 - size.height, width: size.width, height: size.height)
    }

    /// A screen without a menu bar strip shows no icons. The window's own occlusion state is of no use:
    /// macOS 26 draws menu bar icons elsewhere and reports the original window as hidden.
    static func visibleIcon(_ icon: NSRect, screen: NSRect, usable: NSRect) -> NSRect? {
        screen.maxY - usable.maxY > 5 && screen.contains(NSPoint(x: icon.midX, y: icon.midY)) ? icon : nil
    }

    func requestPermission() async {}
    func isAllowed() async -> Bool { true }

    func send(_ alert: Texts.Alert) {
        if alert.isOutage {
            outage = alert
            isDismissed = false
        } else {
            notices = (notices + [alert]).suffix(Self.noticeLimit)
            scheduleNoticeRemoval()
        }
        render()
        if playsSound, alert.health == .red { NSSound(named: "Funk")?.play() }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: [alert.title, alert.body].filter { !$0.isEmpty }.joined(separator: ", "),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// Silently brings the outage row up to date; `nil` means nothing is down.
    func showOutage(_ alert: Texts.Alert?) {
        outage = alert
        render()
    }

    /// Hides the window until the next outage.
    func dismiss() {
        isDismissed = true
        notices = []
        render()
    }

    func click() { onClick?() }

    /// The pointer is over the window: keep the notices.
    func hold() {
        isHeld = true
        closing?.cancel()
    }

    func release() {
        isHeld = false
        scheduleNoticeRemoval()
    }

    /// The cross takes the place of the time while the pointer is over the window.
    private func showCross() {
        cross?.isHidden = !isHeld
        times.forEach { $0.alphaValue = isHeld ? 0 : 1 }
    }

    private func scheduleNoticeRemoval() {
        closing?.cancel()
        guard !isHeld, !notices.isEmpty else { return }
        closing = Task { [weak self, lifetime] in
            try? await Task.sleep(for: lifetime)
            guard !Task.isCancelled, let self else { return }
            self.notices = []
            self.render()
        }
    }

    /// Also moves the window, because the icon shifts when its neighbors or the screens change.
    func render() {
        let shown = isDismissed ? notices : rows
        guard !isSuppressed, !shown.isEmpty, let content = panel.contentView else {
            // No mouse exit arrives from a window that is gone.
            if isHeld { release() }
            panel.orderOut(nil)
            return
        }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        times = []
        shown.forEach { stack.addArrangedSubview(row($0)) }
        showCross()
        content.layoutSubtreeIfNeeded()
        let frame = place(content.fittingSize)
        if panel.isVisible {
            panel.setFrame(frame, display: true)
        } else {
            appear(at: frame)
        }
        panel.invalidateShadow()
    }

    /// Only fades: an animated frame would win over a new size that comes meanwhile.
    private func appear(at frame: NSRect) {
        panel.setFrame(frame, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 1
        }
    }

    private func row(_ alert: Texts.Alert) -> NSView {
        func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = font
            field.textColor = color
            field.isSelectable = false
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return field
        }
        let cube = NSImageView(image: CubeIcon.image(alert.health, size: 32))
        cube.setContentHuggingPriority(.required, for: .horizontal)
        let title = label(alert.title, .systemFont(ofSize: 13, weight: .semibold), .labelColor)
        title.maximumNumberOfLines = 1
        title.lineBreakMode = .byTruncatingTail
        let body = label(alert.body, .systemFont(ofSize: 12), .secondaryLabelColor)
        body.maximumNumberOfLines = 8
        body.preferredMaxLayoutWidth = Self.width - 32 - 32 - 12
        let time = label(alert.time ?? "", .systemFont(ofSize: 11), .tertiaryLabelColor)
        times.append(time)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)

        let head = NSStackView()
        head.alignment = .firstBaseline
        head.setViews([title], in: .leading)
        head.setViews([time], in: .trailing)
        let text = NSStackView(views: alert.body.isEmpty ? [head] : [head, body])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.widthAnchor.constraint(equalToConstant: Self.width - 32 - 32 - 12).isActive = true
        head.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        let row = NSStackView(views: [cube, text])
        row.spacing = 12
        row.widthAnchor.constraint(equalToConstant: Self.width - 32).isActive = true
        return row
    }
}

private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PopupBackground: NSView {
    private weak var popup: AlertPopup?
    let cross = NSButton()

    init(popup: AlertPopup, content: NSView) {
        self.popup = popup
        super.init(frame: .zero)
        fill(with: Self.material(around: content))
        let hide = Texts.shared.t("popup.hide")
        cross.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: hide)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        cross.isBordered = false
        cross.contentTintColor = .secondaryLabelColor
        cross.toolTip = hide
        cross.isHidden = true
        cross.target = self
        cross.action = #selector(dismiss)
        cross.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cross)
        NSLayoutConstraint.activate([
            cross.topAnchor.constraint(equalTo: topAnchor, constant: 4), cross.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            cross.widthAnchor.constraint(equalToConstant: 20), cross.heightAnchor.constraint(equalToConstant: 20),
        ])
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: hide) { [weak popup] in
            popup?.dismiss()
            return true
        }])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityRole(.button)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Liquid Glass where the system has it, the popover material before.
    private static func material(around content: NSView) -> NSView {
        let radius: CGFloat = 20
        // Older Command Line Tools, the newest ones for macOS 14, do not know the class at all.
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            glass.contentView = content
            return glass
        }
        #endif
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        // A mask, unlike a layer radius, also shapes the window shadow.
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        effect.maskImage = mask
        effect.fill(with: content)
        return effect
    }

    /// The whole window is one button, except the cross.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === cross ? cross : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) {
        popup?.hold()
    }
    override func mouseExited(with event: NSEvent) {
        popup?.release()
    }
    override func mouseUp(with event: NSEvent) { popup?.click() }
    @objc private func dismiss() {
        popup?.dismiss()
    }
    override func accessibilityPerformPress() -> Bool {
        popup?.click()
        return true
    }
}

private extension NSView {
    func fill(with view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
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

    func requestPermission() async { await current.requestPermission() }
    func isAllowed() async -> Bool { await current.isAllowed() }
    func send(_ alert: Texts.Alert) { current.send(alert) }
}
