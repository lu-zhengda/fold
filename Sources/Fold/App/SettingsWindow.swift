import AppKit
import SwiftUI

@MainActor
final class SettingsWindowPresenter: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private var enablePasteHandler: () -> Void = {}
    private var openBoardHandler: (UUID) -> Void = { _ in }

    func show(settings: FoldSettings, store: ShelfStore, enablePaste: @escaping () -> Void, openBoard: @escaping (UUID) -> Void = { _ in }) {
        enablePasteHandler = enablePaste
        openBoardHandler = openBoard
        let window = self.window ?? makeWindow(settings: settings, store: store)
        self.window = window
        NSApp.setActivationPolicy(.regular)
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        _ = MainActor.assumeIsolated {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func makeWindow(settings: FoldSettings, store: ShelfStore) -> NSWindow {
        let host = NSHostingView(rootView: FoldSettingsView(
            settings: settings,
            store: store,
            enablePaste: { [weak self] in self?.enablePasteHandler() },
            openBoard: { [weak self] in self?.openBoardHandler($0) }
        ))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Fold"
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.toolbar = nil
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentMinSize = NSSize(width: SettingsChrome.minWidth, height: SettingsChrome.minHeight)
        window.contentView = host
        window.delegate = self
        window.center()
        return window
    }
}
