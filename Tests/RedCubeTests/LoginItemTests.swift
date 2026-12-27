import Foundation
import ServiceManagement
import Testing
@testable import RedCube

@MainActor @Suite final class LoginItemTests {
    private let suite = "redcube-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let app = URL(filePath: "/Applications/RedCube.app")
    private var calls = 0

    deinit { UserDefaults().removePersistentDomain(forName: suite) }

    private func launch(_ status: SMAppService.Status = .notRegistered, from bundle: URL? = nil, fails: Bool = false) {
        LoginItem.enableOnce(defaults: defaults, bundle: bundle ?? app, status: status) {
            calls += 1
            if fails { throw CocoaError(.featureUnsupported) }
        }
    }

    /// Whoever turns it off, here or in System Settings, is not overruled at the next launch.
    @Test func turnsOnOnlyOnce() {
        launch(.notFound)
        #expect(calls == 1)
        launch()
        #expect(calls == 1)
    }

    @Test func triesAgainAfterAFailure() {
        launch(fails: true)
        launch()
        #expect(calls == 2)
    }

    @Test(arguments: [SMAppService.Status.enabled, .requiresApproval]) func respectsAnEarlierChoice(status: SMAppService.Status) {
        launch(status)
        launch()
        #expect(calls == 0)
    }

    /// From the disk image the login item would point to a path that soon disappears.
    @Test(arguments: ["/Volumes/RedCube/RedCube.app", "/private/var/folders/x/AppTranslocation/1/d/RedCube.app"])
    func waitsForAPermanentPlace(path: String) {
        launch(from: URL(filePath: path))
        #expect(calls == 0)
        launch()
        #expect(calls == 1)
    }
}
