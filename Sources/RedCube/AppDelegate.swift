import AppKit
import RedCubeCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let runner = ProcessRunner()
    private var model: AppModel!
    private var status: StatusController!
    private var outages: OutageWatcher?
    private var settings: SettingsWindowController!
    private var log: EventLog?
    private var signals: [any DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = ProcessInfo.processInfo.environment
        let directory = env["REDCUBE_CONFIG_DIR"].map { URL(filePath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "RedCube")
        let texts = Texts.shared
        let popup = AlertPopup { [weak self] in self?.status?.alertFrame($0) ?? NSRect(origin: .zero, size: $0) }
        do {
            model = try AppModel(store: ConfigStore(directory: directory), runner: runner, notifier: AlertRouter(
                popup: popup,
                system: SystemNotifier(),
                style: { [weak self] in self?.model?.engine.config.alertStyle ?? .popup }
            ))
        } catch {
            // Going on with defaults could later overwrite a file that is only unreadable now.
            let alert = NSAlert()
            alert.messageText = texts.t("alert.unreadable.title")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // A trial run with its own config leaves the system alone.
        if env["REDCUBE_CONFIG_DIR"] == nil { LoginItem.enableOnce() }
        log = EventLog(path: env["REDCUBE_LOG"])
        settings = SettingsWindowController(model: model)
        NSApp.mainMenu = MainMenu.make(texts: texts, settings: settings)
        status = StatusController(model: model, onHistory: { popup.isSuppressed = $0 }) { [weak self] in self?.settings.show() }

        let notifier = model.notifier
        notifier.onClick = { [weak self] in self?.status.showHistory() }
        Task { await notifier.requestPermission() }
        if let backup = model.corruptBackup {
            notifier.send(.init(title: texts.t("alert.corrupt.title"), body: texts.t("alert.corrupt.body", backup.lastPathComponent)))
        }

        let engine = model.engine
        engine.onRound = { [weak self] in self?.log?.round($0) }
        engine.onAlert = { [weak self] events in
            for event in events {
                let alert = texts.alert(event)
                notifier.send(alert)
                self?.log?.alert(alert)
            }
        }
        let handoffFile = Handoff.file(in: directory), handoff = Handoff.read(handoffFile)
        makeUpdater(handoffFile, popup)
        // Still the old version: the new one did not start and was taken back.
        if let handoff, handoff.version != Self.version { model.updater?.markFailed(handoff.version) }
        if handoff?.isPopupDismissed == true { popup.dismiss() }
        outages = OutageWatcher(engine: engine, popup: popup, texts: texts)
        followIcon(popup)
        watchSleep(engine)
        quitOnSignals()
        engine.start(from: handoff?.engine)
        model.updater?.start()
        Task {
            // Tells the helper that this version works.
            try? await Task.sleep(for: .seconds(3))
            try? FileManager.default.removeItem(at: handoffFile)
        }
    }

    private static var version: String? { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String }

    private func makeUpdater(_ handoffFile: URL, _ popup: AlertPopup) {
        let app = Bundle.main.bundleURL
        guard let version = Self.version.flatMap(AppVersion.init), let feed = Updater.Feed(Bundle.main.infoDictionary),
              LoginItem.isPermanent(app) else { return }
        model.updater = Updater(version: version, feed: feed, app: app, runner: runner, host: .init(
            isAutomatic: { [weak self] in self?.model.engine.config.autoUpdate == true },
            isQuiet: { [weak self] in
                guard let self else { return false }
                return !self.settings.isInUse && !self.status.isHistoryShown && NSApp.modalWindow == nil
            },
            restart: { [weak self] update in
                guard let self else { return }
                let environment = ProcessInfo.processInfo.environment.filter { ["REDCUBE_CONFIG_DIR", "REDCUBE_LOG"].contains($0.key) }
                self.settings.commit()
                do {
                    try Handoff(version: "\(update.version)", isPopupDismissed: popup.isDismissed, engine: self.model.engine.state).write(to: handoffFile)
                    try update.swap(with: app)
                    do {
                        try Relauncher.start(app: app, update: update, handoff: handoffFile, environment: environment)
                    } catch {
                        try update.swap(with: app)
                        throw error
                    }
                } catch {
                    try? FileManager.default.removeItem(at: handoffFile)
                    throw error
                }
                NSApp.terminate(nil)
            }
        ))
    }

    func applicationWillTerminate(_ notification: Notification) {
        settings?.commit()
        model?.engine.stop()
        runner.killAll()
    }

    /// The menu bar moves with the active screen and disappears in full screen.
    private func followIcon(_ popup: AlertPopup) {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { popup.render() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { popup.render() }
        }
    }

    private func watchSleep(_ engine: Engine) {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { engine.systemWillSleep() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { engine.systemDidWake() }
        }
    }

    /// `kill` and Ctrl+C take the same path as Quit, so no curl is left behind.
    private func quitOnSignals() {
        signals = [SIGTERM, SIGINT].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            return source
        }
    }
}
