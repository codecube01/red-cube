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

@MainActor @Suite struct HistoryStripsTests {
    private let texts: Texts
    private let strips: HistoryStrips
    private let window: NSWindow

    init() throws {
        let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Resources/ru.lproj")
        texts = Texts(bundle: try #require(Bundle(url: resources)))
        strips = HistoryStrips(texts: texts)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = strips
    }

    private func show(_ rounds: [Round]) {
        strips.update(rounds)
        window.contentView?.layoutSubtreeIfNeeded()
    }

    /// The round under a point of the visible strip.
    private func shown(atVisibleX x: CGFloat) -> Int? { strips.bars.index(at: strips.barsScroll.contentView.bounds.minX + x) }

    @Test func rowsShowTheNewestRound() {
        show([round(5), round(4)])
        #expect(strips.names.map(\.stringValue) == ["ya", "git", "grp"])
        #expect(strips.values.map(\.stringValue) == ["100 мс", ">10s", "210 мс"])
        show([round(7), round(5)])
        #expect(strips.values.map(\.stringValue) == ["102 мс", "410 мс", "17/19"])
    }

    @Test func newestRoundIsAtTheRightEdge() {
        show((0..<100).reversed().map { round($0) })
        let width = strips.barsScroll.contentView.bounds.width
        #expect(width > 200)
        #expect((width + BarsView.gap).truncatingRemainder(dividingBy: BarsView.step) == 0)
        #expect(shown(atVisibleX: width - 1) == 0)
        #expect(shown(atVisibleX: width - 1 - BarsView.step) == 1)
        #expect(strips.bars.index(at: 1) == 99)
    }

    @Test func fewRoundsLeaveTheLeftEmpty() {
        show([round(1), round(0)])
        #expect(shown(atVisibleX: 5) == nil)
        #expect(shown(atVisibleX: strips.barsScroll.contentView.bounds.width - 1) == 0)
    }

    @Test func scrolledStripKeepsItsPlace() throws {
        var rounds = (0..<100).reversed().map { round($0) }
        show(rounds)
        strips.barsScroll.contentView.scroll(to: NSPoint(x: 160, y: 0))
        let before = rounds[try #require(shown(atVisibleX: 50))].id
        // The hour is not full yet, then the oldest rounds start to leave.
        for i in 100..<106 {
            rounds.insert(round(i), at: 0)
            if i > 102 { rounds.removeLast() }
            show(rounds)
        }
        #expect(rounds[try #require(shown(atVisibleX: 50))].id == before)
    }

    @Test func pointerShowsThatRound() {
        show((0..<20).reversed().map { round($0) })
        #expect(strips.details == ["ya 114", "git 410", "grp 210"])
        strips.point(at: 12, row: 2)
        #expect(strips.details == ["ya 102", "git 410", "grp 17/19, 205"])
        #expect(strips.pointedTime != nil)
        #expect(strips.bars.toolTip == "a.example.com: DNS\nb.example.com: >10s")
        strips.point(at: nil, row: nil)
        #expect(strips.details == ["ya 114", "git 410", "grp 210"])
        #expect(strips.pointedTime == nil)
        #expect(strips.bars.toolTip == nil)
    }

    @Test func longListDetailsOnlyProblems() {
        let cells = (0..<30).map { Cell(targetID: UUID(), name: "t\($0)", outcome: $0 == 7 ? Outcome(health: .red, reason: .dns) : Outcome(health: .green, ms: 10)) }
        show([Round(finishedAt: start, cells: cells)])
        #expect(strips.names.count == 30)
        #expect(strips.details == ["t7 DNS"])
        #expect(strips.fittingHeight < 520)
    }

    @Test func detailsKeepTheValueOfLongNames() {
        let outcomes = [Outcome(health: .red, reason: .noConnection), Outcome(health: .violet, ms: 1460, ok: 14, total: 19), Outcome(health: .red, reason: .http(502))]
        let cells = outcomes.map { Cell(targetID: UUID(), name: "admin-panel production", outcome: $0) }
        show([Round(finishedAt: start, cells: cells)])
        for (field, value) in zip(strips.detailFields, ["нет связи", "14/19, 1460", "HTTP 502"]) {
            #expect(field.stringValue.hasPrefix("adm"))
            #expect(field.stringValue.hasSuffix("… " + value))
            #expect(field.intrinsicContentSize.width <= field.frame.width)
        }
    }

    @Test func scrollerHasRoomUnderTheBars() {
        show([round(0)])
        #expect(strips.barsScroll.frame.height >= CGFloat(strips.names.count) * strips.bars.rowHeight + 8)
    }

    @Test func headerKeepsItsMargins() async throws {
        let deps = EngineDeps(curl: { url, _ in HostResult(host: url, httpCode: 0, ms: 1, exitCode: 28, viaProxy: false) },
                              command: { _ in ProcessResult(exitCode: 0, stdout: "", timedOut: false) },
                              sleep: { _ in try await Task.sleep(for: .microseconds(100)) }, now: { Date() })
        let targets = (0..<5).map { Target(name: "t\($0)", kind: .url("https://t\($0).example.com")) }
        let engine = Engine(config: Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: targets), deps: deps)
        engine.start()
        while engine.policy.downSince.count < 5 { try await Task.sleep(for: .milliseconds(5)) }
        engine.stop()
        let controller = HistoryViewController(engine: engine) {}
        window.contentView = controller.view
        controller.viewWillAppear()
        window.setContentSize(controller.preferredContentSize)
        controller.view.layoutSubtreeIfNeeded()
        let header = controller.header.convert(controller.header.bounds, to: nil)
        let strips = controller.strips.convert(controller.strips.bounds, to: nil)
        #expect(controller.header.arrangedSubviews.count == 3)
        #expect(controller.view.bounds.height - header.maxY >= 14)
        #expect(header.minY - strips.maxY >= 10)
    }

    @Test func newTargetHasNoBarsInOldRounds() {
        let old = Round(finishedAt: start, cells: [Cell(targetID: ya, name: "ya", outcome: Outcome(health: .green, ms: 1))])
        show([round(1), old])
        #expect(strips.bars.cell(row: 1, index: 0)?.name == "git")
        #expect(strips.bars.cell(row: 1, index: 1) == nil)
        strips.point(at: 1, row: 1)
        #expect(strips.details == ["ya 1"])
        show([])
        #expect(strips.names.isEmpty)
        #expect(strips.details.isEmpty)
    }

    @Test func reopenedHistoryStartsAtTheNewest() async throws {
        let deps = EngineDeps(curl: { url, _ in HostResult(host: url, httpCode: 200, ms: 1, exitCode: 0, viaProxy: false) },
                              command: { _ in ProcessResult(exitCode: 0, stdout: "", timedOut: false) },
                              sleep: { _ in try await Task.sleep(for: .microseconds(100)) }, now: { Date() })
        let engine = Engine(config: .default, deps: deps)
        engine.start()
        while engine.history.rounds.count < 90 { try await Task.sleep(for: .milliseconds(5)) }
        engine.stop()
        let controller = HistoryViewController(engine: engine) {}
        window.contentView = controller.view
        controller.viewWillAppear()
        window.contentView?.layoutSubtreeIfNeeded()
        let clip = controller.strips.barsScroll.contentView
        let end = clip.bounds.minX
        #expect(end > 0)
        clip.scroll(to: .zero)
        controller.viewDidDisappear()
        controller.viewWillAppear()
        #expect(clip.bounds.minX == end)
    }

    @Test func headerNamesDownTargets() {
        let cells = [Cell(targetID: git, name: "git", outcome: Outcome(health: .red, reason: .timeout)),
                     Cell(targetID: ya, name: "ya", outcome: Outcome(health: .green, ms: 1))]
        #expect(HistoryHeader.lines(cells: cells, downSince: [git: start], texts: texts).map(\.name) == ["git не отвечает"])
        let many = (0..<9).map { Cell(targetID: UUID(), name: "t\($0)", outcome: Outcome(health: .red, reason: .dns)) }
        let since = Dictionary(uniqueKeysWithValues: many.map { ($0.targetID, start) })
        let lines = HistoryHeader.lines(cells: many, downSince: since, texts: texts)
        #expect(lines.count == 3)
        #expect(lines.last?.name == "и ещё 7")
    }
}
