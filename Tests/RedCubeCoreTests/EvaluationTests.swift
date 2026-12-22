import Testing
@testable import RedCubeCore

private func result(_ code: Int = 200, ms: Int = 120, exit: Int32 = 0, proxy: Bool = false, host: String = "h") -> HostResult {
    HostResult(host: host, httpCode: code, ms: ms, exitCode: exit, viaProxy: proxy)
}

@Suite struct EvaluationTests {
    @Test(arguments: [(120, Health.green), (1499, .green), (1500, .yellow), (9000, .yellow)])
    func slowThreshold(ms: Int, expected: Health) {
        let o = Evaluation.url(result(ms: ms), slowMs: 1500)
        #expect(o.health == expected)
        #expect(o.ms == ms)
        #expect(o.reason == nil)
    }

    @Test func urlSucceedsBelow400() {
        #expect(Evaluation.url(result(399), slowMs: 1500).health == .green)
    }

    @Test(arguments: [400, 403, 502])
    func urlFailsOnHTTPError(code: Int) {
        let o = Evaluation.url(result(code), slowMs: 1500)
        #expect(o.health == .red)
        #expect(o.reason == .http(code))
    }

    @Test(arguments: [
        (28, false, FailureReason.timeout), (28, true, .timeout), (6, false, .dns), (5, true, .proxy), (97, true, .proxy),
        (7, false, .noConnection), (7, true, .proxy), (35, false, .tls), (60, false, .tls), (52, false, .curl(52)),
    ] as [(Int32, Bool, FailureReason)])
    func reasonFromExitCode(exit: Int32, proxy: Bool, expected: FailureReason) {
        let o = Evaluation.url(result(0, exit: exit, proxy: proxy), slowMs: 1500)
        #expect(o.health == .red)
        #expect(o.reason == expected)
    }

    @Test func curlErrorBeatsHTTPCode() {
        // The server answered 200 and then stalled: curl reports both the code and the timeout.
        #expect(Evaluation.url(result(200, exit: 28), slowMs: 1500).reason == .timeout)
        #expect(Evaluation.group([result(200, exit: 28)], slowMs: 1500).health == .red)
    }

    @Test func groupAcceptsAnyCodeExcept403() {
        let o = Evaluation.group([result(404), result(500), result(200)], slowMs: 1500)
        #expect(o.health == .green)
        #expect(o.ok == 3)
        #expect(o.total == 3)
        let blocked = Evaluation.group([result(403)], slowMs: 1500)
        #expect(blocked.health == .red)
        #expect(blocked.reason == .http(403))
    }

    @Test func partialGroupIsVioletEvenWhenSlow() {
        let good = (0..<16).map { result(ms: 5000, host: "ok\($0)") }
        let bad = (0..<3).map { result(0, exit: 28, host: "bad\($0)") }
        let o = Evaluation.group(good + bad, slowMs: 1500)
        #expect(o.health == .violet)
        #expect(o.ok == 16)
        #expect(o.total == 19)
        #expect(o.ms == 5000)
        #expect(o.failures == (0..<3).map { HostFailure(host: "bad\($0)", reason: .timeout) })
    }

    @Test func deadGroupReportsMostFrequentReason() {
        let o = Evaluation.group([result(0, exit: 6), result(0, exit: 28), result(0, exit: 28)], slowMs: 1500)
        #expect(o.health == .red)
        #expect(o.reason == .timeout)
        #expect(o.ok == 0)
        #expect(o.total == 3)
        #expect(o.ms == nil)
    }

    @Test func reasonTieGoesToFirstHost() {
        let o = Evaluation.group([result(0, exit: 6), result(0, exit: 28), result(0, exit: 28), result(0, exit: 6)], slowMs: 1500)
        #expect(o.reason == .dns)
    }

    @Test func slowGroupIsYellow() {
        #expect(Evaluation.group([result(ms: 100), result(ms: 1500), result(ms: 1600)], slowMs: 1500).health == .yellow)
    }

    @Test func emptyGroupHasNoHosts() {
        let o = Evaluation.group([], slowMs: 1500)
        #expect(o.health == .red)
        #expect(o.reason == .noHosts)
    }

    @Test func medianTakesLowerMiddle() {
        #expect(Evaluation.lowerMedian([4, 1, 3, 2]) == 2)
        #expect(Evaluation.lowerMedian([3, 1, 2]) == 2)
        #expect(Evaluation.lowerMedian([]) == nil)
    }

    @Test func worstHealthWins() {
        #expect(Evaluation.worst([.yellow, .violet]) == .violet)
        #expect(Evaluation.worst([.green, .red, .violet]) == .red)
        #expect(Evaluation.worst([]) == nil)
    }
}
