import Foundation
import Observation
import RedCubeCore

/// Shared state of the windows: the engine, the config file and the notification channel.
@MainActor @Observable final class AppModel {
    let engine: Engine
    let notifier: any Notifier
    @ObservationIgnored let store: ConfigStore
    let corruptBackup: URL?

    init(store: ConfigStore, runner: ProcessRunner, notifier: any Notifier) throws {
        self.store = store
        self.notifier = notifier
        let loaded = try store.load()
        corruptBackup = loaded.corruptBackup
        engine = Engine(config: loaded.config, deps: .live(runner))
    }

    /// The file goes first: if it cannot be written, the running config stays as it was.
    func save(_ config: Config) throws {
        try config.validate()
        try store.save(config)
        engine.apply(config)
    }
}
