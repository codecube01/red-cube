import Foundation
import Observation
import RedCubeCore

/// Finds, checks and installs new versions. Installing waits until nobody looks at the app.
@MainActor @Observable final class Updater {
    enum Phase: Equatable { case idle, checking, current, ready(String), failed }

    struct Feed {
        let url: URL
        let key: Data

        init(url: URL, key: Data) { self.url = url; self.key = key }

        init?(_ info: [String: Any]?) {
            guard let url = (info?["RedCubeUpdateURL"] as? String).flatMap(URL.init(string:)),
                  let key = (info?["RedCubeUpdateKey"] as? String).flatMap({ Data(base64Encoded: $0) }) else { return nil }
            self.init(url: url, key: key)
        }
    }

    /// The parts of the app that an update depends on.
    struct Host {
        var isAutomatic: @MainActor () -> Bool
        var isQuiet: @MainActor () -> Bool
        /// Leaves the state for the next version, starts it and quits.
        var restart: @MainActor (StagedUpdate) throws -> Void
    }

    private(set) var phase = Phase.idle
    let version: AppVersion
    @ObservationIgnored private let feed: Feed
    @ObservationIgnored private let app: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let runner: ProcessRunner
    @ObservationIgnored private let host: Host
    @ObservationIgnored private var staged: StagedUpdate?
    @ObservationIgnored private var loop: Task<Void, Never>?

    private static let failedKey = "failedUpdate"

    init(version: AppVersion, feed: Feed, app: URL, defaults: UserDefaults = .standard, runner: ProcessRunner, host: Host) {
        self.version = version; self.feed = feed; self.app = app
        self.defaults = defaults; self.runner = runner; self.host = host
    }

    func start() {
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            var next = ContinuousClock.now
            while !Task.isCancelled {
                guard let self else { return }
                if self.host.isAutomatic() {
                    if ContinuousClock.now >= next {
                        await self.check()
                        next = .now + (self.phase == .failed ? .seconds(30 * 60) : .seconds(6 * 3600))
                    }
                    if self.staged != nil, self.host.isAutomatic(), self.host.isQuiet() { self.install() }
                }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    /// A version that did not start is tried again only when the user asks.
    func check(byUser: Bool = false) async {
        guard phase != .checking else { return }
        phase = .checking
        do {
            // The folder of the app has to be writable for the exchange; without that a download is useless.
            guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw UpdateError.notWritable }
            let manifest = try UpdateManifest.open(try await fetch(feed.url), key: feed.key)
            guard let found = AppVersion(manifest.version), found > (staged?.version ?? version), runsHere(manifest),
                  byUser || defaults.string(forKey: Self.failedKey) != manifest.version else {
                phase = staged.map { .ready("\($0.version)") } ?? .current
                return
            }
            let archive = try await fetch(feed.url.deletingLastPathComponent().appending(path: manifest.file))
            let new = try await StagedUpdate.unpack(archive, manifest, replacing: app, runner: runner)
            if let staged { try? FileManager.default.removeItem(at: staged.folder) }
            staged = new
            phase = .ready("\(new.version)")
        } catch {
            phase = staged.map { .ready("\($0.version)") } ?? .failed
        }
    }

    func install() {
        guard let staged else { return }
        do {
            try host.restart(staged)
        } catch {
            markFailed("\(staged.version)")
            try? FileManager.default.removeItem(at: staged.folder)
            self.staged = nil
            phase = .failed
        }
    }

    func markFailed(_ version: String) { defaults.set(version, forKey: Self.failedKey) }

    private func runsHere(_ manifest: UpdateManifest) -> Bool {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        guard let own = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"),
              let needed = AppVersion(manifest.minimumSystem) else { return false }
        return own >= needed
    }

    private func fetch(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw UpdateError.badResponse(code) }
        return data
    }
}
