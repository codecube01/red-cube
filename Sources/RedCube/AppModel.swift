import Foundation
import Observation
import RedCubeCore

/// Shared state of the windows: the engine, the config file and the notification channel.
@MainActor @Observable final class AppModel {
    let engine: Engine
    let notifier: any Notifier
    @ObservationIgnored let store: ConfigStore
    let corruptBackup: URL?
    /// Missing where the app cannot replace itself: on a disk image, in tests.
    var updater: Updater?
    @ObservationIgnored private var pendingImport: Config?

    init(store: ConfigStore, runner: ProcessRunner, notifier: any Notifier, deps: EngineDeps? = nil) throws {
        self.store = store
        self.notifier = notifier
        let loaded = try store.load()
        corruptBackup = loaded.corruptBackup
        engine = Engine(config: loaded.config, deps: deps ?? .live(runner))
    }

    /// The file goes first: if it cannot be written, the running config stays as it was.
    func save(_ config: Config) throws {
        try config.validate()
        try store.save(config)
        engine.apply(config)
    }

    enum ImportResult: Equatable { case applied, needsConfirmation(commands: [String]) }

    /// A file with commands changes nothing until `confirmImport`.
    func importConfig(_ data: Data) throws -> ImportResult {
        let config = try ConfigStore.decode(data)
        try config.validate()
        guard config.commands.isEmpty else {
            pendingImport = config
            return .needsConfirmation(commands: config.commands)
        }
        try save(config)
        return .applied
    }

    func confirmImport() throws {
        guard let config = pendingImport else { throw ConfigError.malformed }
        pendingImport = nil
        try save(config)
    }

    func cancelImport() { pendingImport = nil }
}
