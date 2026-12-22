import AppKit

/// Never visible, but its shortcuts are what makes copy and paste work in the settings window.
@MainActor enum MainMenu {
    static func make(texts: Texts, settings: SettingsWindowController? = nil) -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: texts.t("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        if let settings {
            app.addItem(withTitle: texts.t("history.settings"), action: #selector(SettingsWindowController.show), keyEquivalent: ",").target = settings
        }
        let edit = NSMenu(title: texts.t("menu.edit"))
        edit.addItem(withTitle: texts.t("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: texts.t("menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: texts.t("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: texts.t("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: texts.t("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: texts.t("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        for submenu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }
}
