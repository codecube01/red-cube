import AppKit
import UserNotifications

@MainActor protocol Notifier: AnyObject {
    var onClick: (() -> Void)? { get set }
    /// Shows the system prompt once; macOS remembers the answer.
    func requestPermission()
    func isAllowed() async -> Bool
    func send(title: String, body: String)
}

@MainActor final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    var onClick: (() -> Void)?
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() {
        Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    func isAllowed() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task {
            // Also waits for the answer when an outage comes before the user has replied to the prompt.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await MainActor.run { onClick?() }
    }
}
