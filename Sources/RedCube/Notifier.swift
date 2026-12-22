import AppKit
import UserNotifications

@MainActor protocol Notifier: AnyObject {
    var onClick: (() -> Void)? { get set }
    /// Shows the system prompt once and waits for the answer; macOS remembers it.
    func requestPermission() async
    func isAllowed() async -> Bool
    func send(_ alert: Texts.Alert)
}

@MainActor final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    var onClick: (() -> Void)?
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func isAllowed() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    func send(_ alert: Texts.Alert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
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
