import AppKit
import UserNotifications

@MainActor protocol Notifier: AnyObject {
    var onClick: (() -> Void)? { get set }
    func send(title: String, body: String)
}

@MainActor final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    var onClick: (() -> Void)?
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task {
            // The first call shows the system prompt; later calls return the stored answer.
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                if granted { try await center.add(request) }
                NSLog("RedCube notification: granted=%d", granted ? 1 : 0)
            } catch {
                NSLog("RedCube notification failed: %@", String(describing: error))
            }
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
