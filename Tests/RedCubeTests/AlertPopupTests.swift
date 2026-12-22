import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

private let down = Texts.Alert(title: "git", body: ">10s", health: .red)
private let up = Texts.Alert(title: "ya", body: "", health: .green)

@MainActor private final class Recorder: Notifier {
    var onClick: (() -> Void)?
    var sent: [String] = []
    var requests = 0
    func requestPermission() { requests += 1 }
    let allowed: Bool
    init(allowed: Bool) { self.allowed = allowed }
    func isAllowed() async -> Bool { allowed }
    func send(_ alert: Texts.Alert) { sent.append(alert.title) }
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
        popup.close()
    }

    @Test func alertsOfOneMomentShareTheWindow() {
        let popup = popup()
        popup.send(down)
        let height = popup.panel.frame.height
        popup.send(up)
        #expect(popup.alerts == [down, up])
        #expect(popup.panel.frame.height > height)
        for _ in 0..<5 { popup.send(up) }
        #expect(popup.alerts.count == 3)
        popup.close()
    }

    @Test func closesByItselfAndForgets() async throws {
        let popup = popup(lifetime: .milliseconds(50))
        popup.send(down)
        #expect(try await until { !popup.panel.isVisible })
        popup.send(up)
        #expect(popup.alerts == [up])
        popup.close()
    }

    @Test func staysUnderThePointer() async throws {
        let popup = popup(lifetime: .milliseconds(50))
        popup.send(down)
        popup.hold()
        try await Task.sleep(for: .milliseconds(200))
        #expect(popup.panel.isVisible)
        popup.release()
        #expect(try await until { !popup.panel.isVisible })
    }

    @Test func clickOpensHistoryAndCloses() async throws {
        let popup = popup()
        var clicks = 0
        popup.onClick = { clicks += 1 }
        popup.send(down)
        popup.click()
        #expect(clicks == 1)
        #expect(!popup.panel.isVisible)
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
        router.requestPermission()
        router.send(down)
        #expect(await router.isAllowed())
        style = .system
        router.requestPermission()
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
}
