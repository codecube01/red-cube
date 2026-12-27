import Foundation
import Testing
@testable import RedCubeCore

/// Replaces time, curl and shell commands. Time moves only when a test releases a sleep.
@MainActor private final class World {
    var now = Date(timeIntervalSince1970: 1_000_000)
    var sleeps: [Duration] = []
    var curlCalls: [String] = []
    var commandCalls: [String] = []
    var exitCodes: [String: Int32] = [:]
    var held: Set<String> = []
    var commandResult = ProcessResult(exitCode: 0, stdout: "a.example.com\nb.example.com\n", timedOut: false)
    private var pendingSleep: (id: UUID, duration: Duration, continuation: CheckedContinuation<Void, any Error>)?

    var isSleeping: Bool { pendingSleep != nil }

    func sleep(_ duration: Duration) async throws {
        sleeps.append(duration)
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { c.resume(throwing: CancellationError()) } else { pendingSleep = (id, duration, c) }
            }
        } onCancel: {
            Task { @MainActor in
                guard let pending = self.pendingSleep, pending.id == id else { return }
                self.pendingSleep = nil
                pending.continuation.resume(throwing: CancellationError())
            }
        }
    }

    func wakeSleeper() {
        guard let pending = pendingSleep else { return }
        pendingSleep = nil
        now += Double(pending.duration.components.seconds)
        pending.continuation.resume()
    }

    func curl(_ url: String) async throws -> HostResult {
        curlCalls.append(url)
        // Deliberately ignores cancellation, like a reply that arrives at the last moment.
        while held.contains(url) { try? await Task.sleep(for: .milliseconds(1)) }
        let exit = exitCodes[url] ?? 0
        return HostResult(host: url, httpCode: exit == 0 ? 200 : 0, ms: 100, exitCode: exit, viaProxy: false)
    }

    func command(_ text: String) -> ProcessResult {
        commandCalls.append(text)
        return commandResult
    }

    var deps: EngineDeps {
        EngineDeps(curl: { url, _ in try await self.curl(url) }, command: { await self.command($0) },
                   sleep: { try await self.sleep($0) }, now: { MainActor.assumeIsolated { self.now } })
    }
}

private let ya = "https://ya.ru", ex = "https://example.com"

@MainActor @Suite struct EngineTests {
    private let world = World()

    private func engine(_ targets: [Target]) -> (Engine, () -> [String]) {
        let engine = Engine(config: Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: targets), deps: world.deps)
        final class Log { var lines: [String] = [] }
        let log = Log()
        engine.onAlert = { events in
            for event in events {
                switch event {
                case .down(let cells): log.lines.append("down:" + cells.map(\.name).joined(separator: ","))
                case .recovered(let cells): log.lines.append("recovered:" + cells.map(\.name).joined(separator: ","))
                }
            }
        }
        return (engine, { log.lines })
    }

    private func eventually(_ what: Comment, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(1)) }
        try #require(condition(), what)
    }

    /// Releases the current sleep and waits for the next finished round.
    private func nextRound(_ engine: Engine) async throws {
        try await eventually("engine sleeps") { world.isSleeping }
        let count = world.sleeps.count
        world.wakeSleeper()
        try await eventually("round finished") { world.sleeps.count > count && world.isSleeping }
    }

    /// Gives wrongly started work a chance to show up.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(30)) }

    @Test func waitsFiveSecondsThenKeepsInterval() async throws {
        let (engine, _) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        try await eventually("first sleep") { world.isSleeping }
        #expect(world.curlCalls.isEmpty)
        #expect(engine.iconHealth == nil)
        try await nextRound(engine)
        try await nextRound(engine)
        #expect(world.sleeps == [.seconds(5), .seconds(10), .seconds(10)])
        #expect(engine.history.rounds.count == 2)
        #expect(engine.iconHealth == .green)
    }

    @Test func roundEndsWithTheSlowestTarget() async throws {
        let (engine, _) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        world.held = [ex]
        engine.start()
        try await eventually("sleep") { world.isSleeping }
        world.wakeSleeper()
        try await eventually("both checked in parallel") { world.curlCalls.count == 2 }
        try await settle()
        #expect(engine.history.rounds.isEmpty)
        #expect(world.sleeps.count == 1)
        world.held = []
        try await eventually("round") { world.isSleeping }
        #expect(engine.history.rounds.first?.cells.map(\.name) == ["ya", "ex"])
    }

    @Test func editDuringRoundDropsItsResult() async throws {
        let target = Target(name: "ya", kind: .url(ya))
        let (engine, alerts) = engine([target])
        world.held = [ya]
        world.exitCodes[ya] = 28
        engine.start()
        try await eventually("sleep") { world.isSleeping }
        world.wakeSleeper()
        try await eventually("check started") { world.curlCalls == [ya] }
        var config = engine.config
        config.targets = [Target(name: "ex", kind: .url(ex))]
        engine.apply(config)
        try await eventually("new round") { world.isSleeping }
        world.held = []
        try await settle()
        #expect(engine.history.rounds.map { $0.cells.map(\.name) } == [["ex"]])
        #expect(alerts() == [])
        #expect(world.sleeps == [.seconds(5), .seconds(10)])
    }

    @Test func pauseAndSleepDoNotRepeatAlerts() async throws {
        world.exitCodes[ya] = 28
        let (engine, alerts) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        try await nextRound(engine)
        #expect(alerts() == ["down:ya"])
        engine.pause()
        #expect(engine.iconHealth == nil)
        engine.resume()
        try await eventually("round after resume") { engine.history.rounds.count == 2 }
        engine.systemWillSleep()
        engine.systemDidWake()
        try await eventually("wake delay") { world.sleeps.last == .seconds(5) && world.isSleeping }
        try await nextRound(engine)
        #expect(engine.history.rounds.count == 3)
        #expect(alerts() == ["down:ya"])
        world.exitCodes = [:]
        try await nextRound(engine)
        #expect(alerts() == ["down:ya", "recovered:ya"])
    }

    @Test func oldResultsAreNotShownAsCurrentAfterPauseOrSleep() async throws {
        let (engine, _) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        try await nextRound(engine)
        #expect(engine.iconHealth == .green)
        engine.pause()
        world.held = [ya]
        engine.resume()
        #expect(engine.iconHealth == nil)
        world.held = []
        try await eventually("round after resume") { engine.iconHealth == .green }
        engine.systemWillSleep()
        engine.systemDidWake()
        #expect(engine.iconHealth == nil)
    }

    /// The next version after an update, with targets that got new ids from the file.
    private func successor(of old: Engine, names: [String] = ["ya", "ex"], after delay: TimeInterval = 3) async throws -> (Engine, () -> [String]) {
        let state = try JSONDecoder().decode(EngineState.self, from: JSONEncoder().encode(old.state))
        old.stop()
        // The one sleep of this world must not belong to the old engine any more.
        try await eventually("old engine stopped") { !world.isSleeping }
        world.now += delay
        let (new, log) = engine(zip(names, [ya, ex]).map { Target(name: $0, kind: .url($1)) })
        new.start(from: state)
        return (new, log)
    }

    @Test func updateKeepsHistoryAndOutages() async throws {
        world.exitCodes[ex] = 28
        let (old, _) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        old.start()
        try await nextRound(old)
        let (new, log) = try await successor(of: old)
        #expect(new.iconHealth == .red)
        #expect(new.history.rounds.count == 1)
        #expect(new.policy.downSince == old.policy.downSince)
        try await nextRound(new)
        #expect(log().isEmpty)
        world.exitCodes = [:]
        try await nextRound(new)
        #expect(log() == ["recovered:ex"])
        #expect(new.history.rounds.count == 3)
    }

    @Test func updateKeepsThePause() async throws {
        let (old, _) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        old.pause()
        let (new, _) = try await successor(of: old)
        try await settle()
        #expect(new.isPaused)
        #expect(!world.isSleeping)
    }

    @Test(arguments: [(["ya", "other"], 3), (["ya", "ex"], 600)] as [([String], Double)]) func foreignOrOldStateIsIgnored(names: [String], delay: Double) async throws {
        let (old, _) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        old.start()
        try await nextRound(old)
        let (new, _) = try await successor(of: old, names: names, after: delay)
        #expect(new.iconHealth == nil)
        #expect(new.history.rounds.isEmpty)
    }

    @Test func startsPausedWithoutCheckOnLaunch() async throws {
        let config = Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [Target(name: "ya", kind: .url(ya))], checkOnLaunch: false)
        let engine = Engine(config: config, deps: world.deps)
        engine.start()
        try await settle()
        #expect(engine.isPaused)
        #expect(!world.isSleeping)
        #expect(world.curlCalls.isEmpty)
        engine.resume()
        try await eventually("round after resume") { engine.iconHealth == .green }
    }

    @Test func wakingWhilePausedStaysPaused() async throws {
        let (engine, _) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        engine.pause()
        engine.systemWillSleep()
        engine.systemDidWake()
        engine.apply(engine.config)
        try await settle()
        #expect(!world.isSleeping)
        #expect(world.curlCalls.isEmpty)
        #expect(engine.isPaused)
    }

    @Test func noChecksWhileAsleep() async throws {
        let (engine, _) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        try await nextRound(engine)
        engine.systemWillSleep()
        try await settle()
        #expect(!world.isSleeping)
        #expect(world.curlCalls.count == 1)
    }

    @Test func disabledTargetsAreIgnored() async throws {
        world.exitCodes[ex] = 28
        let (engine, alerts) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", enabled: false, kind: .url(ex))])
        engine.start()
        try await nextRound(engine)
        #expect(world.curlCalls == [ya])
        #expect(alerts() == [])
    }

    @Test func nothingEnabledMeansGrayAndNoRounds() async throws {
        let (engine, _) = engine([Target(name: "ya", enabled: false, kind: .url(ya))])
        engine.start()
        try await settle()
        world.wakeSleeper()
        try await settle()
        #expect(engine.iconHealth == nil)
        #expect(engine.history.rounds.isEmpty)
    }

    @Test func disablingRedTargetIsSilentAndEnablingStartsClean() async throws {
        world.exitCodes[ya] = 28
        let (engine, alerts) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        engine.start()
        try await nextRound(engine)
        #expect(engine.iconHealth == .red)
        var config = engine.config
        config.targets[0].enabled = false
        engine.apply(config)
        #expect(engine.iconHealth == .green)
        try await eventually("round without it") { engine.history.rounds.count == 2 }
        #expect(alerts() == ["down:ya"])
        config = engine.config
        config.targets[0].enabled = true
        engine.apply(config)
        try await eventually("round with it") { engine.history.rounds.count == 3 }
        #expect(alerts() == ["down:ya", "down:ya"])
    }

    @Test func editedTargetKeepsItsIDButStartsClean() async throws {
        world.exitCodes[ya] = 28
        let (engine, alerts) = engine([Target(name: "ya", kind: .url(ya))])
        engine.start()
        try await nextRound(engine)
        var config = engine.config
        config.targets[0].name = "renamed"
        engine.apply(config)
        #expect(engine.config.targets[0].id == config.targets[0].id)
        #expect(engine.iconHealth == nil)
        try await eventually("round") { engine.history.rounds.count == 2 }
        #expect(alerts() == ["down:ya", "down:renamed"])
    }

    @Test func editingAnotherTargetKeepsAlertState() async throws {
        world.exitCodes[ya] = 28
        let (engine, alerts) = engine([Target(name: "ya", kind: .url(ya)), Target(name: "ex", kind: .url(ex))])
        engine.start()
        try await nextRound(engine)
        var config = engine.config
        config.targets[1].name = "renamed"
        config.targets.swapAt(0, 1)
        engine.apply(config)
        try await eventually("round") { engine.history.rounds.count == 2 }
        #expect(alerts() == ["down:ya"])
        #expect(engine.history.rounds.map { $0.cells.map(\.name) } == [["renamed", "ya"], ["ya", "ex"]])
    }

    @Test func groupChecksHostsFromList() async throws {
        world.exitCodes["https://b.example.com/"] = 6
        let (engine, _) = engine([Target(name: "g", kind: .hosts(["a.example.com", "b.example.com"]))])
        engine.start()
        try await nextRound(engine)
        let outcome = try #require(engine.history.rounds.first?.cells.first?.outcome)
        #expect(outcome.health == .violet)
        #expect(outcome.failures == [HostFailure(host: "b.example.com", reason: .dns)])
    }

    @Test func commandRunsEveryFiveMinutesAndAfterEditOrWake() async throws {
        let (engine, _) = engine([Target(name: "g", kind: .command("list"))])
        engine.start()
        try await nextRound(engine)
        #expect(world.commandCalls.count == 1)
        for _ in 0..<29 { try await nextRound(engine) }
        #expect(world.commandCalls.count == 1)
        try await nextRound(engine)
        #expect(world.commandCalls.count == 2)
        engine.apply(engine.config)
        try await eventually("after edit") { world.commandCalls.count == 3 && world.isSleeping }
        engine.systemWillSleep()
        engine.systemDidWake()
        try await eventually("wake delay") { world.sleeps.last == .seconds(5) && world.isSleeping }
        try await nextRound(engine)
        #expect(world.commandCalls.count == 4)
    }

    @Test(arguments: [
        (ProcessResult(exitCode: 1, stdout: "a.example.com\n", timedOut: false), CommandError.exit(1)),
        (ProcessResult(exitCode: 0, stdout: "\n", timedOut: false), .empty),
        (ProcessResult(exitCode: 137, stdout: "a.example.com\n", timedOut: true), .timeout),
    ])
    func failedCommandKeepsLastList(result: ProcessResult, error: CommandError) async throws {
        let (engine, _) = engine([Target(name: "g", kind: .command("list"))])
        engine.start()
        try await nextRound(engine)
        let id = engine.config.targets[0].id
        #expect(engine.commandErrors.isEmpty)
        world.commandResult = result
        engine.apply(engine.config)
        try await eventually("second round") { engine.history.rounds.count == 2 }
        #expect(engine.commandErrors == [id: error])
        #expect(engine.history.rounds[0].cells[0].outcome.total == 2)
        #expect(engine.iconHealth == .green)
    }

    @Test func withoutAnyListRetriesEveryRound() async throws {
        let good = world.commandResult
        world.commandResult = ProcessResult(exitCode: 127, stdout: "", timedOut: false)
        let (engine, alerts) = engine([Target(name: "g", kind: .command("list"))])
        engine.start()
        try await nextRound(engine)
        try await nextRound(engine)
        #expect(world.commandCalls.count == 2)
        #expect(engine.history.rounds[0].cells[0].outcome.reason == .noHosts)
        #expect(alerts() == ["down:g"])
        world.commandResult = good
        try await nextRound(engine)
        #expect(engine.iconHealth == .green)
        #expect(engine.commandErrors.isEmpty)
    }

    @Test func liveCurlTellsProxyFromTarget() async throws {
        let live = EngineDeps.live(ProcessRunner())
        let direct = try await live.curl("http://127.0.0.1:1", nil)
        #expect(Evaluation.url(direct, slowMs: 1500).reason == .noConnection)
        let proxied = try await live.curl("http://127.0.0.1:1", "http://127.0.0.1:1")
        #expect(Evaluation.url(proxied, slowMs: 1500).reason == .proxy)
    }

    @Test func liveCommandGoesThroughShell() async throws {
        let result = try await EngineDeps.live(ProcessRunner()).command("printf 'a\\nb\\n' | tail -1")
        #expect(result == ProcessResult(exitCode: 0, stdout: "b\n", timedOut: false))
    }
}
