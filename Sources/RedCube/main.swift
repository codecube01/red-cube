import AppKit

@MainActor final class SpikeDelegate: NSObject, NSApplicationDelegate {
    let notifier = SystemNotifier()
    func applicationDidFinishLaunching(_ notification: Notification) {
        notifier.onClick = { NSLog("RedCube notification clicked") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            self.notifier.send(title: "RedCube", body: "Проверка 2, после пересборки: кликните")
        }
    }
}

let app = NSApplication.shared
let delegate = SpikeDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
