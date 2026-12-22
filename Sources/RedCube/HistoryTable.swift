import AppKit
import RedCubeCore

/// One round per row, newest on top. Chips of the same target are equally wide, so columns line up.
@MainActor final class HistoryTable: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let rowHeight: CGFloat = 22

    let scrollView = NSScrollView()
    let tableView = NSTableView()
    private let texts: Texts
    private var rounds: [Round] = []
    private var widths: [UUID: CGFloat] = [:]
    private let timeFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm:ss"
        return format
    }()

    init(texts: Texts) {
        self.texts = texts
        super.init()
        let column = NSTableColumn(identifier: .init("round"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = .zero
        tableView.selectionHighlightStyle = .none
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.dataSource = self
        tableView.delegate = self
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
    }

    /// The width that shows the longest row without scrolling sideways.
    var contentWidth: CGFloat { tableView.tableColumns[0].width }

    func update(_ new: [Round]) {
        let clip = scrollView.contentView
        let offset = clip.bounds.origin
        let added = rounds.first.map { top in new.firstIndex { $0.id == top.id } ?? 0 } ?? 0
        rounds = new
        measure()
        tableView.reloadData()
        guard offset.y > 0, added > 0 else { return }
        tableView.layoutSubtreeIfNeeded()
        clip.scroll(to: NSPoint(x: offset.x, y: offset.y + CGFloat(added) * Self.rowHeight))
        scrollView.reflectScrolledClipView(clip)
    }

    func scrollToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func measure() {
        var known: [String: CGFloat] = [:]
        widths = [:]
        var widest: CGFloat = 0
        for round in rounds {
            for cell in round.cells {
                let text = texts.cell(cell)
                let width = known[text] ?? ChipView.width(of: text)
                known[text] = width
                widths[cell.targetID] = max(widths[cell.targetID] ?? 0, width)
            }
        }
        for round in rounds {
            widest = max(widest, round.cells.reduce(RoundView.chipsStart) { $0 + (widths[$1.targetID] ?? 0) + RoundView.gap })
        }
        tableView.tableColumns[0].width = widest + RoundView.gap
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rounds.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("RoundView")
        let view = tableView.makeView(withIdentifier: id, owner: nil) as? RoundView ?? RoundView()
        view.identifier = id
        let round = rounds[row]
        view.show(time: timeFormat.string(from: round.finishedAt), chips: round.cells.map { cell in
            let hosts = cell.outcome.failures.map { "\($0.host): \(texts.reason($0.reason))" }
            return (texts.cell(cell), cell.name, cell.outcome.health, hosts.isEmpty ? nil : hosts.joined(separator: "\n"), widths[cell.targetID] ?? 0)
        })
        return view
    }
}

@MainActor private final class RoundView: NSView {
    static let gap: CGFloat = 4
    static let chipsStart: CGFloat = 82
    private let time = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        time.font = HistoryTable.font
        time.textColor = .tertiaryLabelColor
        time.frame = NSRect(x: 14, y: 4, width: Self.chipsStart - 16, height: 14)
        addSubview(time)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(time text: String, chips: [(text: String, name: String, health: Health, toolTip: String?, width: CGFloat)]) {
        time.stringValue = text
        var views = subviews.compactMap { $0 as? ChipView }
        while views.count > chips.count { views.removeLast().removeFromSuperview() }
        while views.count < chips.count {
            let chip = ChipView()
            addSubview(chip)
            views.append(chip)
        }
        var x = Self.chipsStart
        for (view, chip) in zip(views, chips) {
            view.frame = NSRect(x: x, y: 2, width: chip.width, height: HistoryTable.rowHeight - 4)
            view.show(chip.text, name: chip.name, chip.health)
            view.toolTip = chip.toolTip
            x += chip.width + Self.gap
        }
    }
}

final class ChipView: NSView {
    private static let padding: CGFloat = 7
    private(set) var text = ""
    private var name = ""
    private var health = Health.green

    static func width(of text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: HistoryTable.font]).width) + padding * 2
    }

    func show(_ text: String, name: String, _ health: Health) {
        self.text = text
        self.name = name
        self.health = health
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text)
        needsDisplay = true
    }

    /// Healthy results are plain text with a green number, so a filled chip always means a problem.
    override func draw(_ dirtyRect: NSRect) {
        let line = NSMutableAttributedString(string: text, attributes: [.font: HistoryTable.font])
        let whole = NSRange(location: 0, length: line.length)
        let nameRange = NSRange(location: 0, length: min((name as NSString).length, line.length))
        let fill: NSColor? = switch health {
        case .green: nil
        case .yellow: CubeIcon.color(.yellow)
        case .violet: CubeIcon.color(.violet)
        case .red: CubeIcon.color(.red)
        }
        if let fill {
            fill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
            line.addAttribute(.foregroundColor, value: health == .yellow ? NSColor.black : .white, range: whole)
        } else {
            line.addAttribute(.foregroundColor, value: NSColor.systemGreen, range: whole)
            line.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: nameRange)
        }
        line.draw(at: NSPoint(x: Self.padding, y: (bounds.height - line.size().height) / 2))
    }
}
