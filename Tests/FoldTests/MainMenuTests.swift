import AppKit
import XCTest
@testable import Fold

final class MainMenuTests: XCTestCase {
    @MainActor
    private final class ActionTarget: NSObject {
        @objc func checkForUpdates() {}
        @objc func openSettings() {}
        @objc func quit() {}
    }

    @MainActor
    func testFoldAppMenuContainsStandardItemsInOrder() throws {
        let app = NSApplication.shared
        let target = ActionTarget()
        let actions = MainMenu.Actions(
            checkForUpdates: #selector(ActionTarget.checkForUpdates),
            openSettings: #selector(ActionTarget.openSettings),
            quit: #selector(ActionTarget.quit)
        )

        let built = MainMenu.make(application: app, target: target, actions: actions)
        XCTAssertEqual(built.mainMenu.items.map(\.title), ["Fold", "Edit"])

        let appMenu = try XCTUnwrap(built.mainMenu.items.first?.submenu)
        let titles = appMenu.items.map { $0.isSeparatorItem ? "---" : $0.title }
        XCTAssertEqual(titles, [
            "About Fold",
            "Check for Updates…",
            "---",
            "Settings…",
            "---",
            "Services",
            "---",
            "Hide Fold",
            "Hide Others",
            "Show All",
            "---",
            "Quit Fold",
        ])

        let about = try XCTUnwrap(appMenu.item(withTitle: "About Fold"))
        XCTAssertEqual(about.action, #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        XCTAssertEqual(about.keyEquivalent, "")
        XCTAssertTrue(about.target === app)

        let updates = try XCTUnwrap(appMenu.item(withTitle: "Check for Updates…"))
        XCTAssertEqual(updates.action, #selector(ActionTarget.checkForUpdates))
        XCTAssertEqual(updates.keyEquivalent, "")
        XCTAssertTrue(updates.target === target)

        let settings = try XCTUnwrap(appMenu.item(withTitle: "Settings…"))
        XCTAssertEqual(settings.action, #selector(ActionTarget.openSettings))
        XCTAssertEqual(settings.keyEquivalent, ",")
        XCTAssertEqual(settings.keyEquivalentModifierMask, .command)
        XCTAssertTrue(settings.target === target)

        let services = try XCTUnwrap(appMenu.item(withTitle: "Services"))
        XCTAssertTrue(services.submenu === built.servicesMenu)

        let hide = try XCTUnwrap(appMenu.item(withTitle: "Hide Fold"))
        XCTAssertEqual(hide.action, #selector(NSApplication.hide(_:)))
        XCTAssertEqual(hide.keyEquivalent, "h")
        XCTAssertEqual(hide.keyEquivalentModifierMask, .command)
        XCTAssertTrue(hide.target === app)

        let hideOthers = try XCTUnwrap(appMenu.item(withTitle: "Hide Others"))
        XCTAssertEqual(hideOthers.action, #selector(NSApplication.hideOtherApplications(_:)))
        XCTAssertEqual(hideOthers.keyEquivalent, "h")
        XCTAssertEqual(hideOthers.keyEquivalentModifierMask, [.command, .option])
        XCTAssertTrue(hideOthers.target === app)

        let showAll = try XCTUnwrap(appMenu.item(withTitle: "Show All"))
        XCTAssertEqual(showAll.action, #selector(NSApplication.unhideAllApplications(_:)))
        XCTAssertEqual(showAll.keyEquivalent, "")
        XCTAssertTrue(showAll.target === app)

        let quit = try XCTUnwrap(appMenu.item(withTitle: "Quit Fold"))
        XCTAssertEqual(quit.action, #selector(ActionTarget.quit))
        XCTAssertEqual(quit.keyEquivalent, "q")
        XCTAssertEqual(quit.keyEquivalentModifierMask, .command)
        XCTAssertTrue(quit.target === target)

        let editMenu = try XCTUnwrap(built.mainMenu.item(withTitle: "Edit")?.submenu)
        XCTAssertEqual(editMenu.items.map(\.title), ["Cut", "Copy", "Paste", "Select All"])
        XCTAssertEqual(editMenu.items.map(\.keyEquivalent), ["x", "c", "v", "a"])
    }

    @MainActor
    func testInstallRegistersMainMenuAndServicesMenuOnApplication() throws {
        let app = NSApplication.shared
        let previousMain = app.mainMenu
        let previousServices = app.servicesMenu
        defer {
            app.mainMenu = previousMain
            app.servicesMenu = previousServices
        }

        let target = ActionTarget()
        MainMenu.install(
            on: app,
            target: target,
            actions: MainMenu.Actions(
                checkForUpdates: #selector(ActionTarget.checkForUpdates),
                openSettings: #selector(ActionTarget.openSettings),
                quit: #selector(ActionTarget.quit)
            )
        )

        let servicesItem = try XCTUnwrap(app.mainMenu?.items.first?.submenu?.item(withTitle: "Services"))
        XCTAssertNotNil(app.servicesMenu)
        XCTAssertTrue(app.servicesMenu === servicesItem.submenu)
    }
}
