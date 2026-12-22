import Foundation
import Testing
@testable import RedCubeCore

private let a = UUID(), b = UUID()
private let start = Date(timeIntervalSince1970: 1_000_000)

private func round(_ states: [(UUID, Health)], at seconds: Double = 0) -> Round {
    Round(finishedAt: start + seconds, cells: states.map { id, health in
        Cell(targetID: id, name: id == a ? "a" : "b", outcome: Outcome(health: health, reason: health == .red ? .timeout : nil))
    })
}

/// "down:a,b" or "recovered:a"
private func describe(_ events: [AlertEvent]) -> [String] {
    events.map {
        switch $0 {
        case .down(let cells): "down:" + cells.map(\.name).joined(separator: ",")
        case .recovered(let cells): "recovered:" + cells.map(\.name).joined(separator: ",")
        }
    }
}

@Suite struct AlertPolicyTests {
    var policy = AlertPolicy()

    @Test mutating func redInFirstRoundAlertsOnce() {
        #expect(describe(policy.process(round([(a, .red)]))) == ["down:a"])
        for i in 1...5 { #expect(policy.process(round([(a, .red)], at: Double(i) * 10)).isEmpty) }
        #expect(policy.downSince == [a: start])
    }

    @Test mutating func failuresOfOneRoundAreGrouped() {
        #expect(describe(policy.process(round([(a, .red), (b, .red)]))) == ["down:a,b"])
    }

    @Test(arguments: [Health.green, .yellow, .violet])
    func leavingRedIsRecovery(to health: Health) {
        var policy = AlertPolicy()
        _ = policy.process(round([(a, .red)]))
        #expect(describe(policy.process(round([(a, health)]))) == ["recovered:a"])
        #expect(policy.downSince.isEmpty)
    }

    @Test mutating func yellowAndVioletAreSilent() {
        for health in [Health.green, .yellow, .violet, .green] {
            #expect(policy.process(round([(a, health)])).isEmpty)
        }
    }

    @Test mutating func downComesBeforeRecovery() {
        _ = policy.process(round([(a, .red), (b, .green)]))
        #expect(describe(policy.process(round([(a, .green), (b, .red)]))) == ["down:b", "recovered:a"])
    }

    @Test mutating func flappingAlertsOnEveryChange() {
        let seen = [Health.red, .green, .red, .green].flatMap { describe(policy.process(round([(a, $0)]))) }
        #expect(seen == ["down:a", "recovered:a", "down:a", "recovered:a"])
    }

    @Test mutating func forgottenTargetStartsClean() {
        _ = policy.process(round([(a, .red), (b, .red)]))
        policy.keepOnly([b])
        #expect(Set(policy.downSince.keys) == [b])
        #expect(describe(policy.process(round([(a, .red), (b, .red)]))) == ["down:a"])
    }
}

@Suite struct HistoryTests {
    @Test func keepsOneHourNewestFirst() {
        var history = History()
        for seconds in [0.0, 10, 3600, 3611] { history.add(round([(a, .green)], at: seconds)) }
        #expect(history.rounds.map { $0.finishedAt.timeIntervalSince(start) } == [3611, 3600])
    }

    @Test func roundExactlyOneHourOldStays() {
        var history = History()
        for seconds in [0.0, 3600] { history.add(round([(a, .green)], at: seconds)) }
        #expect(history.rounds.count == 2)
    }
}
