import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

private let down = Texts.Alert(title: "git", body: ">10s", health: .red, isOutage: true)
private let up = Texts.Alert(title: "ya", body: "", health: .green)

@MainActor private final class Recorder: Notifier {
    var onClick: (() -> Void)?
    var sent: [String] = []
    var requests = 0
    func requestPermission() async { requests += 1 }
    let allowed: Bool
    init(allowed: Bool) { self.allowed = allowed }
    func isAllowed() async -> Bool { allowed }
    func send(_ alert: Texts.Alert) { sent.append(alert.title) }
}

@MainActor private final class Site {
    var broken: Set<String> = ["https://a.example.com", "https://b.example.com"]
}

@MainActor @Suite struct AlertPopupTests {
    private func popup(lifetime: Duration = .seconds(60)) -> AlertPopup {
        // Far off screen: the tests must not flash windows at the user.
        AlertPopup(lifetime: lifetime, playsSound: false) { NSRect(origin: NSPoint(x: -20000, y: -20000), size: $0) }
    }

    private func until(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        return condition()
    }

    @Test func showsWithoutTakingFocus() {
        let popup = popup()
        popup.send(down)
        #expect(popup.panel.isVisible)
        #expect(!popup.panel.canBecomeKey)
        #expect(popup.panel.styleMask.contains(.nonactivatingPanel))
        popup.dismiss()
    }

    @Test func outageStaysUntilRecovery() async throws {
        let popup = popup(lifetime: .milliseconds(30))
        popup.send(down)
        try await Task.sleep(for: .milliseconds(200))
        #expect(popup.panel.isVisible)
        popup.showOutage(nil)
        popup.send(up)
        #expect(popup.rows == [up])
        #expect(try await until { !popup.panel.isVisible })
    }

    @Test func recoveryOfOneTargetKeepsTheOthers() async throws {
        let popup = popup(lifetime: .milliseconds(30))
        popup.send(down)
        let height = popup.panel.frame.height
        popup.send(up)
        #expect(popup.rows == [down, up])
        #expect(popup.panel.frame.height > height)
        #expect(try await until { popup.rows == [down] })
        #expect(popup.panel.isVisible)
        popup.dismiss()
    }

    @Test func noticesStayUnderThePointer() async throws {
        let popup = popup(lifetime: .milliseconds(50))
        popup.send(up)
        popup.hold()
        try await Task.sleep(for: .milliseconds(200))
        #expect(popup.panel.isVisible)
        popup.release()
        #expect(try await until { !popup.panel.isVisible })
    }

    @Test func dismissedOutageReturnsOnlyWithANewOne() {
        let popup = popup()
        popup.send(down)
        popup.dismiss()
        #expect(!popup.panel.isVisible)
        popup.showOutage(down)
        #expect(!popup.panel.isVisible)
        popup.send(down)
        #expect(popup.panel.isVisible)
        popup.dismiss()
    }

    @Test func hidesWhileHistoryIsOpen() {
        let popup = popup()
        popup.send(down)
        popup.isSuppressed = true
        #expect(!popup.panel.isVisible)
        popup.isSuppressed = false
        #expect(popup.panel.isVisible)
        popup.dismiss()
    }

    @Test func clickOpensHistory() {
        let popup = popup()
        var clicks = 0
        popup.onClick = { clicks += 1 }
        popup.send(down)
        popup.click()
        #expect(clicks == 1)
        popup.dismiss()
    }

    @Test func hiddenMenuBarMeansNoIcon() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = NSRect(x: 0, y: 0, width: 1000, height: 770)
        let icon = NSRect(x: 500, y: 770, width: 38, height: 30)
        #expect(AlertPopup.visibleIcon(icon, screen: screen, usable: usable) == icon)
        #expect(AlertPopup.visibleIcon(icon, screen: screen, usable: screen) == nil)
        #expect(AlertPopup.visibleIcon(icon.offsetBy(dx: 5000, dy: 0), screen: screen, usable: usable) == nil)
    }

    @Test func watcherFollowsTheEngine() async throws {
        let site = Site()
        let deps = EngineDeps(
            curl: { url, _ in HostResult(host: url, httpCode: await site.broken.contains(url) ? 500 : 200, ms: 1, exitCode: 0, viaProxy: false) },
            command: { _ in ProcessResult(exitCode: 0, stdout: "", timedOut: false) },
            sleep: { _ in try await Task.sleep(for: .milliseconds(5)) }, now: { Date() })
        let config = Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: ["a", "b"].map {
            Target(name: $0, kind: .url("https://\($0).example.com"))
        })
        let engine = Engine(config: config, deps: deps), popup = popup()
        let watcher = OutageWatcher(engine: engine, popup: popup, texts: Texts(bundle: .main))
        engine.start()
        #expect(try await until { popup.rows.first?.body == "a\u{A0}(HTTP\u{A0}500), b\u{A0}(HTTP\u{A0}500)" })
        site.broken = ["https://b.example.com"]
        #expect(try await until { popup.rows.first?.body == "HTTP 500" })
        engine.pause()
        #expect(try await until { !popup.panel.isVisible })
        engine.resume()
        #expect(try await until { popup.panel.isVisible })
        var edited = engine.config
        edited.alertStyle = .system
        engine.apply(edited)
        #expect(try await until { !popup.panel.isVisible })
        edited.alertStyle = .popup
        engine.apply(edited)
        #expect(try await until { popup.panel.isVisible })
        site.broken = []
        #expect(try await until { !popup.panel.isVisible })
        engine.stop()
        _ = watcher
    }

    @Test func sitsUnderTheIconInsideTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800), size = NSSize(width: 300, height: 60)
        let middle = AlertPopup.frame(size: size, icon: NSRect(x: 500, y: 800, width: 24, height: 24), visible: screen)
        #expect(middle == NSRect(x: 362, y: 734, width: 300, height: 60))
        let edge = AlertPopup.frame(size: size, icon: NSRect(x: 970, y: 800, width: 24, height: 24), visible: screen)
        #expect(edge.maxX == 992)
        let hidden = AlertPopup.frame(size: size, icon: nil, visible: screen)
        #expect(hidden == NSRect(x: 688, y: 728, width: 300, height: 60))
    }

    @Test func routerFollowsTheSetting() async {
        let popup = Recorder(allowed: true), system = Recorder(allowed: false)
        var style = AlertStyle.popup
        let router = AlertRouter(popup: popup, system: system) { style }
        await router.requestPermission()
        router.send(down)
        #expect(await router.isAllowed())
        style = .system
        await router.requestPermission()
        router.send(up)
        #expect(await !router.isAllowed())
        #expect(popup.sent == ["git"])
        #expect(system.sent == ["ya"])
        #expect(system.requests == 1)
        var clicks = 0
        router.onClick = { clicks += 1 }
        popup.onClick?()
        system.onClick?()
        #expect(clicks == 2)
    }

    @Test func growsWhileStillAppearing() async throws {
        var last = NSRect.zero
        let popup = AlertPopup(playsSound: false) { size in
            last = NSRect(origin: NSPoint(x: -20000, y: -20000), size: size)
            return last
        }
        popup.send(.init(title: "a", body: "", health: .red, isOutage: true))
        try await Task.sleep(for: .milliseconds(50))
        popup.send(.init(title: "b", body: "", health: .green))
        try await Task.sleep(for: .milliseconds(500))
        #expect(popup.panel.frame == last)
        popup.dismiss()
    }

    @Test func longListIsShownWhole() throws {
        let popup = AlertPopup(playsSound: false) { NSRect(origin: NSPoint(x: -20000, y: -20000), size: $0) }
        let cells = (1...10).map { Cell(targetID: UUID(), name: "admin-panel production \($0)", outcome: Outcome(health: .red, reason: .noConnection)) }
        let alert = Texts.shared.alert(.down(cells))
        popup.send(alert)
        popup.panel.contentView?.layoutSubtreeIfNeeded()
        func fields(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
        let content = try #require(popup.panel.contentView)
        let body = try #require(fields(content).first { $0.stringValue == alert.body })
        let needed = body.attributedStringValue.boundingRect(with: NSSize(width: body.frame.width - 4, height: 1000), options: [.usesLineFragmentOrigin])
        #expect(body.frame.height >= floor(needed.height))
        popup.dismiss()
    }

    @Test func crossMakesRoomAndLeaves() throws {
        let popup = popup()
        popup.send(.init(title: "git", body: "", health: .red, isOutage: true, time: "15:42"))
        let content = try #require(popup.panel.contentView)
        let cross = try #require(views(NSButton.self, in: content).first)
        func time() -> NSTextField? { views(NSTextField.self, in: content).first { $0.stringValue == "15:42" } }
        #expect(cross.isHidden)
        #expect(time()?.alphaValue == 1)
        popup.hold()
        #expect(!cross.isHidden)
        #expect(time()?.alphaValue == 0)
        // The history opens and closes: no mouse exit arrives.
        popup.isSuppressed = true
        popup.isSuppressed = false
        #expect(cross.isHidden)
        #expect(time()?.alphaValue == 1)
        popup.dismiss()
    }
}
