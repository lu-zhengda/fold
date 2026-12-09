import AppKit

@MainActor
enum MainMenu {
    struct Actions {
        var checkForUpdates: Selector
        var openSettings: Selector
        var quit: Selector
    }

    static func install(on application: NSApplication, target: AnyObject, actions: Actions) {
        let built = make(application: application, target: target, actions: actions)
        application.mainMenu = built.mainMenu
        application.servicesMenu = built.servicesMenu
    }

    static func make(application: NSApplication, target: AnyObject, actions: Actions) -> (mainMenu: NSMenu, servicesMenu: NSMenu) {
        let main = NSMenu()
        let servicesMenu = NSMenu(title: "Services")

        let appMenu = NSMenu(title: "Fold")
        let about = appMenu.addItem(
            withTitle: "About Fold",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        about.target = application

        let updates = appMenu.addItem(
            withTitle: "Check for Updates…",
            action: actions.checkForUpdates,
            keyEquivalent: ""
        )
        updates.target = target

        appMenu.addItem(.separator())

        let settings = appMenu.addItem(
            withTitle: "Settings…",
            action: actions.openSettings,
            keyEquivalent: ","
        )
        settings.target = target

        appMenu.addItem(.separator())

        let services = appMenu.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        services.submenu = servicesMenu

        appMenu.addItem(.separator())

        let hide = appMenu.addItem(
            withTitle: "Hide Fold",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hide.target = application

        let hideOthers = appMenu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        hideOthers.target = application

        let showAll = appMenu.addItem(
            withTitle: "Show All",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        showAll.target = application

        appMenu.addItem(.separator())

        let quit = appMenu.addItem(
            withTitle: "Quit Fold",
            action: actions.quit,
            keyEquivalent: "q"
        )
        quit.target = target

        let appItem = main.addItem(withTitle: "Fold", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu

        let editMenu = NSMenu(title: "Edit")
        for (title, selector, key) in [
            ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"),
            ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a"),
        ] {
            editMenu.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let editItem = main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu

        return (main, servicesMenu)
    }
}
