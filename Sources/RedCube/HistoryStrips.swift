import AppKit
import RedCubeCore

/// One strip per target, one bar per round, newest on the right. Names and values stay in place
/// while the strips scroll back through the hour; the box below describes the round under the pointer.
@MainActor final class HistoryStrips: NSView {
    static let width: CGFloat = 440
    private static let side: CGFloat = 16
    private static let gap: CGFloat = 12
    private static let detailWidth = (width - side * 2 - 16) / CGFloat(detailColumns)
    private static let detailLimit = 12
    private static let detailColumns = 3
    /// The scroller lies under the bars, not on them.
    private static let scrollerRoom: CGFloat = 8

    let bars = BarsView()
    let barsScroll: NSScrollView = BarsScrollView()
    private(set) var names: [NSTextField] = []
    private(set) var values: [NSTextField] = []
    private(set) var pointedTime: String?
    var details: [String] { detailFields.map(\.stringValue) }

    private let texts: Texts
    private let rowsScroll = NSScrollView()
    private let rows = FlippedView()
    private let axis = AxisView()
    private let box = DetailBox()
    private(set) var detailFields: [NSTextField] = []
    private var rounds: [Round] = []
    private var pointed: (index: Int, row: Int?)?
    /// Bars between the right edge of the view and the newest round.
    private var distance: CGFloat = 0
    private var isPlacing = false
    private let time = HistoryStrips.format("HH:mm:ss")
    private let minutes = HistoryStrips.format("HH:mm")

    init(texts: Texts) {
        self.texts = texts
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        for scroll in [rowsScroll, barsScroll] {
            scroll.drawsBackground = false
            scroll.autohidesScrollers = true
            scroll.scrollerStyle = .overlay
        }
        rowsScroll.hasVerticalScroller = true
        rowsScroll.documentView = rows
        rowsScroll.verticalScrollElasticity = .none
        barsScroll.hasHorizontalScroller = true
        barsScroll.documentView = bars
        barsScroll.verticalScrollElasticity = .none
        rows.addSubview(barsScroll)
        for view in [rowsScroll, axis, box] { addSubview(view) }
        bars.onPoint = { [weak self] in self?.point(at: $0, row: $1) }
        barsScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: barsScroll.contentView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private var rowHeight: CGFloat { names.count > 6 ? 34 : 44 }
    private var rowsHeight: CGFloat { min(CGFloat(names.count), 10) * rowHeight + Self.scrollerRoom }
    private var detailRows: Int {
        let count = names.count > Self.detailLimit ? Self.detailLimit : names.count
        return (count + Self.detailColumns - 1) / Self.detailColumns
    }
    private var boxHeight: CGFloat { CGFloat(detailRows) * 18 + 16 }

    var fittingHeight: CGFloat { names.isEmpty ? 0 : rowsHeight + 20 + boxHeight + 14 }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: fittingHeight) }

    func update(_ new: [Round]) {
        if let top = rounds.first, distance > 0 {
            // Looking at the past: keep it in place while new rounds come in on the right.
            distance += CGFloat(new.firstIndex { $0.id == top.id } ?? 0) * BarsView.step
        }
        rounds = new
        let cells = new.first?.cells ?? []
        fit(&names, to: cells.count, font: .systemFont(ofSize: 13, weight: .semibold), alignment: .left, in: rows)
        fit(&values, to: cells.count, font: .monospacedDigitSystemFont(ofSize: 13, weight: .regular), alignment: .right, in: rows)
        for (row, cell) in cells.enumerated() {
            names[row].stringValue = cell.name
            names[row].toolTip = cell.name
            values[row].stringValue = value(cell)
            values[row].toolTip = values[row].stringValue
            values[row].textColor = Self.textColor(cell.outcome.health, quiet: .labelColor)
        }
        bars.show(new, targets: cells.map(\.targetID))
        if let pointed, pointed.index >= new.count { self.pointed = nil }
        describe()
        invalidateIntrinsicContentSize()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func scrollToNewest() {
        distance = 0
        point(at: nil, row: nil)
        needsLayout = true
        layoutSubtreeIfNeeded()
        rowsScroll.contentView.scroll(to: .zero)
    }

    /// `nil` when the pointer has left the strips.
    func point(at index: Int?, row: Int?) {
        pointed = index.map { ($0, row) }
        describe()
    }

    override func layout() {
        super.layout()
        isPlacing = true
        defer { isPlacing = false }
        let inner = bounds.width - Self.side * 2
        let nameWidth = widest(names, 24, 110), valueWidth = widest(values, 52, 110)
        // Whole bars only: a cut one at the left edge looks like a glitch.
        let room = inner - nameWidth - valueWidth - Self.gap * 2
        let barsWidth = floor((room + BarsView.gap) / BarsView.step) * BarsView.step - BarsView.gap
        let barsX = Self.side + nameWidth + Self.gap + room - barsWidth
        let all = CGFloat(names.count) * rowHeight + Self.scrollerRoom
        rowsScroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: rowsHeight)
        rows.frame = NSRect(x: 0, y: 0, width: bounds.width, height: all)
        for row in names.indices {
            let y = CGFloat(row) * rowHeight + (rowHeight - 17) / 2
            names[row].frame = NSRect(x: Self.side - 2, y: y, width: nameWidth + 4, height: 17)
            values[row].frame = NSRect(x: bounds.width - Self.side - valueWidth - 2, y: y, width: valueWidth + 4, height: 17)
        }
        barsScroll.frame = NSRect(x: barsX, y: 0, width: barsWidth, height: all)
        bars.rowHeight = rowHeight
        bars.frame = NSRect(x: 0, y: 0, width: max(barsWidth, CGFloat(rounds.count) * BarsView.step - BarsView.gap), height: all)
        distance = min(distance, bars.frame.width - barsWidth)
        barsScroll.contentView.scroll(to: NSPoint(x: bars.frame.width - barsWidth - distance, y: 0))
        barsScroll.reflectScrolledClipView(barsScroll.contentView)
        axis.frame = NSRect(x: barsX, y: rowsHeight, width: barsWidth, height: 18)
        box.frame = NSRect(x: Self.side, y: rowsHeight + 20, width: inner, height: boxHeight)
        for (i, field) in detailFields.enumerated() {
            field.frame = NSRect(x: 10 + CGFloat(i % Self.detailColumns) * Self.detailWidth, y: 8 + CGFloat(i / Self.detailColumns) * 18, width: Self.detailWidth, height: 17)
        }
        axis.isHidden = names.isEmpty
        box.isHidden = names.isEmpty
        labelAxis()
    }

    @objc private func scrolled() {
        guard !isPlacing else { return }
        let clip = barsScroll.contentView.bounds
        distance = max(0, bars.frame.width - clip.maxX)
        bars.followPointer()
        labelAxis()
    }

    private func describe() {
        let index = pointed?.index ?? 0
        bars.pointed = pointed?.index
        pointedTime = pointed.map { time.string(from: rounds[$0.index].finishedAt) }
        let cells = rounds.indices.contains(index) ? rounds[index].cells : []
        let listed = cells.count > Self.detailLimit ? Array(cells.filter { $0.outcome.health != .green }.prefix(Self.detailLimit)) : cells
        fit(&detailFields, to: listed.count, font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular), alignment: .left, in: box)
        for (field, cell) in zip(detailFields, listed) { field.attributedStringValue = detail(cell) }
        let hosts = pointed.flatMap { spot in spot.row.flatMap { bars.cell(row: $0, index: spot.index) } }?.outcome.failures ?? []
        let tip = hosts.isEmpty ? nil : hosts.map { "\($0.host): \(texts.reason($0.reason))" }.joined(separator: "\n")
        if bars.toolTip != tip { bars.toolTip = tip }
        let bad = rounds.count { round in round.cells.contains { $0.outcome.health == .red } }
        bars.setAccessibilityLabel(texts.t("history.strips", rounds.count, bad))
        needsLayout = true
        labelAxis()
    }

    private func labelAxis() {
        let clip = barsScroll.contentView.bounds
        guard !rounds.isEmpty, clip.width > 0 else { return }
        let left = bars.index(at: clip.minX + 1) ?? rounds.count - 1
        let right = bars.index(at: clip.maxX - 1) ?? 0
        axis.show(left: minutes.string(from: rounds[left].finishedAt),
                  right: distance < 1 ? texts.t("history.now") : minutes.string(from: rounds[right].finishedAt),
                  leftX: max(0, bars.x(of: left) - clip.minX),
                  pointed: pointed.flatMap { spot in pointedTime.map { ($0, bars.x(of: spot.index) + BarsView.bar / 2 - clip.minX) } })
    }

    private func value(_ cell: Cell) -> String {
        let o = cell.outcome
        return switch o.health {
        case .green, .yellow: "\(o.ms ?? 0) \(texts.t("unit.ms"))"
        case .violet: "\(o.ok ?? 0)/\(o.total ?? 0)"
        case .red: o.reason.map(texts.reason) ?? ""
        }
    }

    private func detail(_ cell: Cell) -> NSAttributedString {
        let o = cell.outcome
        let text = switch o.health {
        case .green, .yellow: "\(o.ms ?? 0)"
        case .violet: "\(o.ok ?? 0)/\(o.total ?? 0), \(o.ms ?? 0)"
        case .red: o.reason.map(texts.reason) ?? ""
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let base = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: o.health == .green ? .regular : .semibold)
        let result = NSAttributedString(string: text, attributes: [
            .font: base, .foregroundColor: Self.textColor(o.health, quiet: .labelColor), .paragraphStyle: style,
        ])
        func line(_ name: String) -> NSAttributedString {
            let line = NSMutableAttributedString(string: "\(name) ", attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style,
            ])
            line.append(result)
            return line
        }
        // A long name gives way to the value, not the other way round.
        var name = cell.name[...], full = line(cell.name)
        while full.size().width > Self.detailWidth - 12, name.count > 1 {
            name = name.dropLast()
            full = line(name.trimmingCharacters(in: .whitespaces) + "…")
        }
        return full
    }

    /// Text needs more contrast than a bar, so its shades differ between the themes.
    private static func textColor(_ health: Health, quiet: NSColor) -> NSColor {
        switch health {
        case .green: quiet
        case .yellow: .themed(light: 0x7D5A00, dark: 0xE9BB52)
        case .violet: .themed(light: 0x7038BD, dark: 0xC09BF2)
        case .red: .themed(light: 0xB92C22, dark: 0xFF8379)
        }
    }

    private func fit(_ fields: inout [NSTextField], to count: Int, font: NSFont, alignment: NSTextAlignment, in parent: NSView) {
        while fields.count > count { fields.removeLast().removeFromSuperview() }
        while fields.count < count {
            let field = NSTextField(labelWithString: "")
            field.font = font
            field.alignment = alignment
            field.lineBreakMode = .byTruncatingTail
            parent.addSubview(field)
            fields.append(field)
        }
    }

    private func widest(_ fields: [NSTextField], _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(fields.map { ceil($0.intrinsicContentSize.width) }.max() ?? 0, low), high)
    }

    private static func format(_ pattern: String) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = pattern
        return format
    }
}

/// Draws the bars of all targets; only the visible part, because an hour is long.
final class BarsView: NSView {
    static let bar: CGFloat = 6
    static let gap: CGFloat = 2
    static let step = bar + gap

    var onPoint: ((Int?, Int?) -> Void)?
    var rowHeight: CGFloat = 44 { didSet { needsDisplay = true } }
    var pointed: Int? { didSet { if pointed != oldValue { needsDisplay = true } } }
    private var rounds: [[UUID: Cell]] = []
    private var targets: [UUID] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ new: [Round], targets: [UUID]) {
        rounds = new.map { Dictionary($0.cells.map { ($0.targetID, $0) }) { first, _ in first } }
        self.targets = targets
        needsDisplay = true
    }

    func cell(row: Int, index: Int) -> Cell? {
        targets.indices.contains(row) && rounds.indices.contains(index) ? rounds[index][targets[row]] : nil
    }

    func x(of index: Int) -> CGFloat { bounds.width - Self.bar - CGFloat(index) * Self.step }

    func index(at x: CGFloat) -> Int? {
        let index = Int(floor((bounds.width - x) / Self.step))
        return rounds.indices.contains(index) ? index : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let area = dirtyRect.intersection(visibleRect)
        guard !area.isEmpty, !rounds.isEmpty else { return }
        let first = max(0, Int((bounds.width - area.maxX) / Self.step))
        let last = min(rounds.count - 1, Int((bounds.width - area.minX) / Self.step))
        guard first <= last else { return }
        for index in first...last {
            for row in targets.indices {
                let height = rowHeight - (index == pointed ? 14 : 20)
                let rect = NSRect(x: x(of: index), y: CGFloat(row) * rowHeight + (rowHeight - height) / 2, width: Self.bar, height: height)
                Self.color(cell(row: row, index: index)?.outcome.health).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
            }
        }
    }

    /// Healthy bars are muted, so that problems stand out. No data is barely visible.
    private static func color(_ health: Health?) -> NSColor {
        switch health {
        case nil: .quaternaryLabelColor
        case .green: .themed(light: 0x6DBB78, dark: 0x3F8F4B)
        case let health?: CubeIcon.color(health)
        }
    }

    /// The strip can move under a resting pointer.
    func followPointer() {
        guard pointed != nil, let window else { return }
        point(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func point(_ spot: NSPoint) {
        let index = visibleRect.contains(spot) ? index(at: spot.x) : nil
        onPoint?(index, index == nil ? nil : Int(spot.y / rowHeight))
    }

    override func mouseEntered(with event: NSEvent) { point(convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { point(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { onPoint?(nil, nil) }
}

/// Scrolls sideways; up and down goes to the list around it. A plain mouse wheel also moves the strips.
private final class BarsScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return super.scrollWheel(with: event) }
        let outer = superview?.enclosingScrollView
        let overflows = (outer?.documentView?.frame.height ?? 0) > (outer?.contentView.bounds.height ?? 0) + 1
        guard !overflows, !event.hasPreciseScrollingDeltas else { return outer?.scrollWheel(with: event) ?? () }
        let end = (documentView?.frame.width ?? 0) - contentView.bounds.width
        let x = min(max(contentView.bounds.minX - event.scrollingDeltaY * BarsView.step * 2, 0), max(end, 0))
        contentView.scroll(to: NSPoint(x: x, y: 0))
        reflectScrolledClipView(contentView)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class DetailBox: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }
}

private final class AxisView: NSView {
    private var left = "", right = "", leftX: CGFloat = 0
    private var pointed: (text: String, x: CGFloat)?

    func show(left: String, right: String, leftX: CGFloat, pointed: (String, CGFloat)?) {
        (self.left, self.right, self.leftX) = (left, right, leftX)
        self.pointed = pointed.map { (text: $0.0, x: $0.1) }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        func line(_ text: String, _ weight: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: weight), .foregroundColor: color])
        }
        var taken = NSRect.null
        if let pointed {
            let text = line(pointed.text, .semibold, .labelColor), width = text.size().width
            let x = min(max(pointed.x - width / 2, 0), bounds.width - width)
            text.draw(at: NSPoint(x: x, y: 2))
            taken = NSRect(x: x - 8, y: 0, width: width + 16, height: bounds.height)
        }
        // The labels at the ends give way to the time under the pointer and to each other.
        let end = line(right, .regular, .secondaryLabelColor)
        let endRect = NSRect(x: bounds.width - end.size().width, y: 0, width: end.size().width, height: bounds.height)
        if !endRect.intersects(taken) { end.draw(at: NSPoint(x: endRect.minX, y: 2)) }
        let start = line(left, .regular, .secondaryLabelColor)
        let startRect = NSRect(x: leftX, y: 0, width: start.size().width + 8, height: bounds.height)
        if !startRect.intersects(taken), !startRect.intersects(endRect) { start.draw(at: NSPoint(x: leftX, y: 2)) }
    }
}

private extension NSColor {
    static func themed(light: Int, dark: Int) -> NSColor {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? color(dark) : color(light) }
    }
}
