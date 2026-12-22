import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

private let ya = UUID(), git = UUID(), grp = UUID()
private let start = Date(timeIntervalSince1970: 1_000_000)

private func round(_ i: Int, gitName: String = "git") -> Round {
    let slow = i % 7 == 3, down = i % 11 == 5
    return Round(finishedAt: start + Double(i) * 10, cells: [
        Cell(targetID: ya, name: "ya", outcome: Outcome(health: slow ? .yellow : .green, ms: slow ? 1720 : 95 + i)),
        Cell(targetID: git, name: gitName, outcome: down ? Outcome(health: .red, reason: .timeout) : Outcome(health: .green, ms: 410)),
        Cell(targetID: grp, name: "grp", outcome: i % 5 == 2
            ? Outcome(health: .violet, ms: 205, ok: 17, total: 19, failures: [HostFailure(host: "a.example.com", reason: .dns), HostFailure(host: "b.example.com", reason: .timeout)])
            : Outcome(health: .green, ms: 210, ok: 19, total: 19)),
    ])
}

@MainActor @Suite struct HistoryTableTests {
    private let texts: Texts
    private let table: HistoryTable
    private let window: NSWindow

    init() throws {
        let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Resources/ru.lproj")
        texts = Texts(bundle: try #require(Bundle(url: resources)))
        table = HistoryTable(texts: texts)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = table.scrollView
    }

    private func show(_ rounds: [Round]) {
        table.update(rounds)
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private var offset: CGFloat { table.scrollView.contentView.bounds.origin.y }

    private func chips(row: Int) throws -> [ChipView] {
        let view = try #require(table.tableView.view(atColumn: 0, row: row, makeIfNecessary: true))
        view.layoutSubtreeIfNeeded()
        return view.subviews.compactMap { $0 as? ChipView }
    }

    @Test func columnsAreAligned() throws {
        let rounds = (0..<12).reversed().map { round($0) }
        show(rounds)
        let columns = try rounds.indices.map { try chips(row: $0).map(\.frame.minX) }
        #expect(columns[0].count == 3)
        #expect(Set(columns).count == 1)
        #expect(try chips(row: 0).map(\.text) == ["ya 106", "git 410", "grp 19/19 210"])
    }

    @Test func groupChipListsFailedHosts() throws {
        show([round(2)])
        #expect(try chips(row: 0).map(\.toolTip) == [nil, nil, "a.example.com: DNS\nb.example.com: >10s"])
    }

    @Test func scrolledListKeepsItsPlace() throws {
        var rounds = (0..<100).reversed().map { round($0) }
        show(rounds)
        table.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 440))
        let before = table.tableView.rows(in: table.scrollView.contentView.bounds).location
        let shown = rounds[before].id
        for i in 100..<103 {
            rounds.insert(round(i), at: 0)
            rounds.removeLast()
            show(rounds)
        }
        let after = table.tableView.rows(in: table.scrollView.contentView.bounds).location
        #expect(rounds[after].id == shown)
        #expect(offset > 440)
    }

    @Test func listAtTheTopFollowsNewRounds() {
        show((0..<100).reversed().map { round($0) })
        #expect(offset == 0)
        show((0..<101).reversed().map { round($0) })
        #expect(offset == 0)
    }

    @Test func reopenedHistoryStartsAtTheTop() async throws {
        let deps = EngineDeps(curl: { url, _ in HostResult(host: url, httpCode: 200, ms: 1, exitCode: 0, viaProxy: false) },
                              command: { _ in ProcessResult(exitCode: 0, stdout: "", timedOut: false) },
                              sleep: { _ in try await Task.sleep(for: .microseconds(100)) }, now: { Date() })
        let engine = Engine(config: .default, deps: deps)
        engine.start()
        while engine.history.rounds.count < 60 { try await Task.sleep(for: .milliseconds(5)) }
        engine.stop()
        let controller = HistoryViewController(engine: engine) {}
        window.contentView = controller.view
        controller.viewWillAppear()
        window.contentView?.layoutSubtreeIfNeeded()
        let clip = controller.table.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: 440))
        #expect(clip.bounds.origin.y == 440)
        controller.viewDidDisappear()
        controller.viewWillAppear()
        #expect(clip.bounds.origin.y == 0)
    }

    @Test func oldRowsKeepOldNames() throws {
        show([round(1, gitName: "renamed"), round(0)])
        #expect(try chips(row: 0)[1].text == "renamed 410")
        #expect(try chips(row: 1)[1].text == "git 410")
    }

    @Test func headerNamesDownTargets() {
        let cells = [Cell(targetID: git, name: "git", outcome: Outcome(health: .red, reason: .timeout)),
                     Cell(targetID: ya, name: "ya", outcome: Outcome(health: .green, ms: 1))]
        #expect(HistoryHeader.lines(cells: cells, downSince: [git: start], texts: texts).map(\.name) == ["git не отвечает"])
        let many = (0..<9).map { Cell(targetID: UUID(), name: "t\($0)", outcome: Outcome(health: .red, reason: .dns)) }
        let since = Dictionary(uniqueKeysWithValues: many.map { ($0.targetID, start) })
        let lines = HistoryHeader.lines(cells: many, downSince: since, texts: texts)
        #expect(lines.count == 6)
        #expect(lines.last?.name == "и ещё 4")
    }
}
