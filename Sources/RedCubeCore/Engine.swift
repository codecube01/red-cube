import Foundation
import Observation

public enum CommandError: Sendable, Equatable {
    case timeout, exit(Int32), empty
}

public struct EngineDeps: Sendable {
    public var curl: @Sendable (_ url: String, _ proxy: String?) async throws -> HostResult
    public var command: @Sendable (String) async throws -> ProcessResult
    public var sleep: @Sendable (Duration) async throws -> Void
    public var now: @MainActor @Sendable () -> Date

    public static func live(_ runner: ProcessRunner) -> EngineDeps {
        let env = ProcessInfo.processInfo.environment
        return EngineDeps(
            curl: { url, proxy in
                // curl stops itself after 10 s; the longer limit only guards against a stuck process.
                let result = try await runner.run(CurlCheck.path, CurlCheck.arguments(url: url, proxy: proxy),
                                                  env: CurlCheck.environment(env), timeout: .seconds(15))
                return CurlCheck.parse(host: url, output: result.stdout, exitCode: result.timedOut ? 28 : result.exitCode,
                                       viaProxy: proxy != nil)
            },
            command: { try await runner.run("/bin/zsh", ["-c", $0], env: env, timeout: .seconds(10)) },
            sleep: { try await Task.sleep(for: $0) },
            now: { Date() }
        )
    }
}

/// Everything the engine knows besides the config, for the next version after an update.
public struct EngineState: Codable, Sendable {
    struct HostList: Codable { var hosts: [String]; var fetchedAt: Date }
    struct Name: Codable { let id: UUID; let name: String }

    let savedAt: Date
    /// Ids are not in the config file, so they travel here, in the order of the targets.
    let targets: [Name]
    let isPaused: Bool
    let history: [Round]
    let latest: [Cell]
    let downSince: [UUID: Date]
    let lists: [UUID: HostList]
}

@MainActor @Observable public final class Engine {
    public private(set) var config: Config
    public private(set) var history = History()
    public private(set) var policy = AlertPolicy()
    public private(set) var isPaused = false
    public private(set) var commandErrors: [UUID: CommandError] = [:]
    @ObservationIgnored public var onAlert: (([AlertEvent]) -> Void)?
    /// For diagnostics: called once per finished round.
    @ObservationIgnored public var onRound: ((Round) -> Void)?

    /// Newest results of the targets that are still enabled and unchanged.
    public private(set) var latest: [Cell] = []

    private typealias HostList = EngineState.HostList

    @ObservationIgnored private let deps: EngineDeps
    @ObservationIgnored private var lists: [UUID: HostList] = [:]
    @ObservationIgnored private var staleLists: Set<UUID> = []
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Grows whenever running work becomes obsolete; late results carry an old number and are dropped.
    @ObservationIgnored private var generation = 0

    private static let settleDelay = Duration.seconds(5)
    private static let listLifetime: TimeInterval = 300

    public init(config: Config, deps: EngineDeps) {
        self.config = config
        self.deps = deps
    }

    /// `nil` means gray: paused, nothing enabled or no finished round yet.
    public var iconHealth: Health? {
        isPaused ? nil : Evaluation.worst(latest.map(\.outcome.health))
    }

    public var state: EngineState {
        EngineState(savedAt: deps.now(), targets: config.targets.map { .init(id: $0.id, name: $0.name) }, isPaused: isPaused,
                    history: history.rounds, latest: latest, downSince: policy.downSince, lists: lists)
    }

    /// Starts paused when the config says not to check on launch, unless it goes on from a state left moments ago.
    public func start(from state: EngineState? = nil) {
        isPaused = !config.checkOnLaunch
        if let state { restore(state) }
        restart(after: Self.settleDelay)
    }

    private func restore(_ state: EngineState) {
        // Later, or with other targets, it says nothing about now.
        guard (0...120).contains(deps.now().timeIntervalSince(state.savedAt)),
              state.targets.map(\.name) == config.targets.map(\.name) else { return }
        config.targets = zip(config.targets, state.targets).map { $0.withID($1.id) }
        isPaused = state.isPaused
        history = History(rounds: state.history)
        latest = state.latest
        policy = AlertPolicy(downSince: state.downSince)
        lists = state.lists
        staleLists = Set(lists.keys)
    }

    public func stop() { cancel() }

    public func pause() {
        isPaused = true
        cancel()
    }

    public func resume() {
        isPaused = false
        // Results from before the break would pass for current ones.
        latest = []
        restart(after: nil)
    }

    public func systemWillSleep() {
        isAsleep = true
        cancel()
    }

    public func systemDidWake() {
        isAsleep = false
        latest = []
        staleLists = Set(lists.keys)
        restart(after: Self.settleDelay)
    }

    /// Unchanged targets keep their alert state; edited, removed and disabled ones are forgotten without an alert.
    public func apply(_ new: Config) {
        let old = Dictionary(uniqueKeysWithValues: config.targets.map { ($0.id, $0) })
        config = new.adoptingIDs(from: config)
        let kept = Set(config.targets.filter { target in
            target.enabled && old[target.id].map(target.sameContent) == true
        }.map(\.id))
        policy.keepOnly(kept)
        latest.removeAll { !kept.contains($0.targetID) }
        lists = lists.filter { kept.contains($0.key) }
        commandErrors = commandErrors.filter { kept.contains($0.key) }
        staleLists = Set(lists.keys)
        restart(after: nil)
    }

    private func cancel() {
        generation += 1
        loop?.cancel()
        loop = nil
    }

    private func restart(after delay: Duration?) {
        cancel()
        guard !isPaused, !isAsleep, config.targets.contains(where: \.enabled) else { return }
        let mine = generation
        loop = Task { [weak self, deps] in
            do {
                if let delay { try await deps.sleep(delay) }
                while let interval = try await self?.runRound(mine) {
                    try await deps.sleep(interval)
                }
            } catch {
                // Only cancellation gets here: failed checks become red results.
            }
        }
    }

    /// Returns the pause before the next round, or `nil` when this loop is obsolete.
    private func runRound(_ mine: Int) async throws -> Duration? {
        guard mine == generation else { return nil }
        let targets = config.targets.filter(\.enabled)
        let slowMs = config.slowThresholdMs
        let cells = try await inParallel(targets) { target in
            Cell(targetID: target.id, name: target.name, outcome: try await self.check(target, slowMs: slowMs, mine))
        }
        guard mine == generation else { return nil }
        let round = Round(finishedAt: deps.now(), cells: cells)
        history.add(round)
        latest = cells
        let events = policy.process(round)
        onRound?(round)
        if !events.isEmpty { onAlert?(events) }
        return .seconds(config.intervalSeconds)
    }

    private func check(_ target: Target, slowMs: Int, _ mine: Int) async throws -> Outcome {
        switch target.kind {
        case .url(let url):
            return Evaluation.url(try await request(host: url, url: url, proxy: target.proxy), slowMs: slowMs)
        case .hosts(let hosts):
            return try await checkGroup(hosts, target, slowMs)
        case .command(let command):
            return try await checkGroup(try await hosts(of: target.id, command, mine), target, slowMs)
        }
    }

    private func checkGroup(_ hosts: [String], _ target: Target, _ slowMs: Int) async throws -> Outcome {
        let results = try await inParallel(hosts) { host in
            try await self.request(host: host, url: HostSource.url(for: host), proxy: target.proxy)
        }
        return Evaluation.group(results, slowMs: slowMs)
    }

    private func request(host: String, url: String, proxy: String?) async throws -> HostResult {
        do {
            let r = try await deps.curl(url, proxy)
            return HostResult(host: host, httpCode: r.httpCode, ms: r.ms, exitCode: r.exitCode, viaProxy: r.viaProxy,
                              proxyReachedNoTarget: r.proxyReachedNoTarget)
        } catch let error as CancellationError {
            throw error
        } catch {
            // curl itself could not start; 2 is its own "failed to initialize" code.
            return HostResult(host: host, httpCode: 0, ms: 0, exitCode: 2, viaProxy: proxy != nil)
        }
    }

    /// Returns the last good list when the command fails, or an empty one if there has never been any.
    private func hosts(of id: UUID, _ command: String, _ mine: Int) async throws -> [String] {
        if let list = lists[id], !staleLists.contains(id), deps.now().timeIntervalSince(list.fetchedAt) < Self.listLifetime {
            return list.hosts
        }
        let startedAt = deps.now()
        var hosts: [String] = []
        var failure: CommandError?
        do {
            let result = try await deps.command(command)
            hosts = HostSource.parse(result.stdout)
            failure = result.timedOut ? .timeout : result.exitCode != 0 ? .exit(result.exitCode) : hosts.isEmpty ? .empty : nil
        } catch let error as CancellationError {
            throw error
        } catch {
            failure = .exit(127)
        }
        guard mine == generation else { throw CancellationError() }
        staleLists.remove(id)
        if commandErrors[id] != failure { commandErrors[id] = failure }
        if failure == nil {
            lists[id] = HostList(hosts: hosts, fetchedAt: startedAt)
        } else {
            // With an older list in hand the next attempt waits the usual five minutes.
            lists[id]?.fetchedAt = startedAt
        }
        return lists[id]?.hosts ?? []
    }
}

/// Runs `work` for all items at once and returns the results in the order of the items.
private func inParallel<Item: Sendable, Output: Sendable>(
    _ items: [Item], _ work: @escaping @Sendable (Item) async throws -> Output
) async throws -> [Output] {
    try await withThrowingTaskGroup(of: (Int, Output).self) { group in
        for (index, item) in items.enumerated() {
            group.addTask { (index, try await work(item)) }
        }
        var results = [Output?](repeating: nil, count: items.count)
        for try await (index, output) in group { results[index] = output }
        return results.compactMap { $0 }
    }
}
