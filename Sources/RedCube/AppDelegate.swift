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
        outages = OutageWatcher(engine: engine, popup: popup, texts: texts)
        followIcon(popup)
        watchSleep(engine)
        quitOnSignals()
        engine.start()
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
