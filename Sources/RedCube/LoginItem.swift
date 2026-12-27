import Foundation
import ServiceManagement

/// Start at login is on by default. macOS keeps the real state, so the app turns it on once and then leaves it to the user.
enum LoginItem {
    private static let key = "loginItemWasSet"

    static func enableOnce(
        defaults: UserDefaults = .standard, bundle: URL = Bundle.main.bundleURL, status: SMAppService.Status = SMAppService.mainApp.status,
        register: () throws -> Void = { try SMAppService.mainApp.register() }
    ) {
        guard !defaults.bool(forKey: key), isPermanent(bundle) else { return }
        if status != .enabled, status != .requiresApproval {
            // Without the mark the next launch tries again.
            do { try register() } catch { return }
        }
        defaults.set(true, forKey: key)
    }

    /// Not the disk image and not the temporary copy that macOS makes of a quarantined app.
    private static func isPermanent(_ bundle: URL) -> Bool {
        !bundle.path.hasPrefix("/Volumes/") && !bundle.path.contains("/AppTranslocation/")
    }
}
