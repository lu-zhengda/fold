import SwiftUI
import Carbon
import ApplicationServices

private final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@main
@MainActor
enum FoldApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = FoldDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class FoldDelegate: NSObject, NSApplicationDelegate {
    private let store = ShelfStore()
    private lazy var settings = FoldSettings()
    private let settingsPresenter = SettingsWindowPresenter()
    private var panel: NSPanel!
    private var status: NSStatusItem!
    private var hotKey: HotKey?
    private var keyMonitor: Any?
    private var target: NSRunningApplication?
    private var outsideClickMonitor: Any?
    private var choosingFile = false
    private var lastExternalApp: NSRunningApplication?
    private let dismissal = PanelDismissal()

    func applicationDidFinishLaunching(_ notification: Notification) {
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
                                                         name: NSWorkspace.didActivateApplicationNotification, object: nil)
        installEditMenu()
        store.start()
        _ = settings
        panel = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = "Fold clipboard history"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: HistorySplitView(
            store: store, use: { [weak self] in self?.use($0) },
            copy: { [weak self] in self?.copyClip($0) },
            dismiss: { [weak self] in self?.hide() },
            openSettings: { [weak self] in self?.openSettings() },
            canPaste: { [weak self] in self?.canPaste ?? false },
            panelDismissal: dismissal
        ))
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            button.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: "Fold clipboard history")
            button.toolTip = "Fold · Clipboard history (⌃⌥V)"
            button.target = self
            button.action = #selector(statusClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        hotKey = HotKey { [weak self] in self?.toggle() }
        store.shortcutAvailable = hotKey?.register() == true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        if launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem { show() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard !dismissal.shouldKeepPanel(reason: .resign, click: nil, windows: []) else {
            if panel?.isVisible == true { panel?.makeKeyAndOrderFront(nil) }
            return
        }
        dismissPanel()
    }

    private func rememberExternalApp(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != NSRunningApplication.current.processIdentifier else { return }
        lastExternalApp = app
    }

    @objc private func appActivated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        rememberExternalApp(app)
        if !choosingFile, panel?.isVisible == true, let app, app != .current, let target, app != target {
            dismissPanel()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    @objc private func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for (title, action) in [("Open Fold", #selector(show)), ("Settings…", #selector(openSettings)), ("Check for Updates…", #selector(checkForUpdates)), (store.paused ? "Resume Capture" : "Pause Capture", #selector(pauseCapture)), ("Quit Fold", #selector(quit))] {
                let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                item.target = self
                if action == #selector(checkForUpdates) { item.isEnabled = settings.canCheck }
            }
            status.menu = menu
            status.button?.performClick(nil)
            status.menu = nil
        } else { toggle() }
    }

    @objc private func openSettings() {
        dismissPanel()
        settings.refreshLoginStatus()
        settingsPresenter.show(settings: settings, store: store, enablePaste: { [weak self] in self?.enablePaste() })
    }

    @objc private func checkForUpdates() {
        dismissPanel()
        NSApp.activate()
        settings.checkNow()
    }

    @objc private func pauseCapture() { store.paused.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func toggle() {
        if panel.isKeyWindow && panel.isVisible { hide() } else { show() }
    }

    /// Presents the shelf without activating Fold, so the frontmost editor keeps typing context until dismiss.
    @objc private func show() {
        dismissal.reset()
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        target = lastExternalApp
        store.capture()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let bounds = screen?.visibleFrame else { return }
        let width = min(Metrics.panelWidth, bounds.width - 24)
        let height = min(Metrics.panelHeight, bounds.height - 24)
        panel.setFrame(NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                              width: width, height: height), display: true)
        store.previewID = nil
        store.query = ""
        store.selection = nil
        store.openCount += 1
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return }
                let windows = NSApp.windows.map { AppWindowFrame(visible: $0.isVisible, frame: $0.frame) }
                let click = PanelDismissal.screenPoint(of: event)
                guard !self.dismissal.shouldKeepPanel(reason: .outsideClick, click: click, windows: windows) else { return }
                self.dismissPanel()
            }
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }

    private func dismissPanel() {
        guard !choosingFile else { return }
        dismissal.reset()
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        panel?.orderOut(nil)
    }

    /// Hides the shelf and yields activation back to the app that owned focus before Fold opened.
    private func hide() {
        dismissPanel()
        if NSApp.isActive {
            if let target, !target.isTerminated {
                NSApp.yieldActivation(to: target)
                target.activate(from: .current, options: [])
            }
            NSApp.hide(nil)
        }
    }

    private var allowsInsertion: Bool {
        UserDefaults.standard.object(forKey: "automaticInsertion") as? Bool ?? true
    }

    private var canPaste: Bool { allowsInsertion && target?.isTerminated == false && AXIsProcessTrusted() }

    private func authorizeFile(_ url: URL) -> URL? {
        let picker = NSOpenPanel()
        picker.title = "Allow Fold to Copy This Item"
        picker.message = "Select “\(url.lastPathComponent)” to let Fold put it on the clipboard."
        picker.prompt = "Allow"
        picker.directoryURL = url.deletingLastPathComponent()
        picker.nameFieldStringValue = url.lastPathComponent
        picker.canChooseDirectories = url.hasDirectoryPath
        picker.canChooseFiles = !url.hasDirectoryPath
        picker.allowsMultipleSelection = false
        choosingFile = true
        defer { choosingFile = false }
        let accepted = picker.runModal() == .OK
        if !accepted { panel.makeKeyAndOrderFront(nil) }
        return accepted ? picker.url : nil
    }

    private func copyClip(_ clip: Clip) {
        if store.restore(clip, authorizeFile: authorizeFile) { hide() }
    }

    private func use(_ clip: Clip) {
        guard store.restore(clip, authorizeFile: authorizeFile) else { return }
        let destination = canPaste ? target : nil
        hide()
        if let destination {
            pasteWhenActive(destination, revision: NSPasteboard.general.changeCount, attempts: 12)
        }
    }

    private func pasteWhenActive(_ app: NSRunningApplication, revision: Int, attempts: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
            guard !app.isTerminated, NSPasteboard.general.changeCount == revision else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
                if attempts > 1 { self?.pasteWhenActive(app, revision: revision, attempts: attempts - 1) }
                return
            }
            let source = CGEventSource(stateID: .privateState)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
                event?.flags = .maskCommand
                event?.postToPid(app.processIdentifier)
            }
        }
    }

    private func enablePaste() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        store.message(AXIsProcessTrustedWithOptions(options) ? "Automatic insertion is enabled" : "Allow Fold in System Settings → Privacy & Security → Accessibility")
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard !choosingFile, panel.isVisible, panel.attachedSheet == nil,
              event.window === panel || (event.window == nil && panel.isKeyWindow) else { return event }
        let editing = (panel.firstResponder as? NSTextView)?.isFieldEditor == true
        guard let shortcut = ShelfShortcuts.match(ShelfKeypress(
            keyCode: event.keyCode,
            characters: event.characters,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags,
            editing: editing,
            queryIsEmpty: store.query.isEmpty,
            previewOpen: store.previewID != nil
        )) else { return event }
        if event.isARepeat && !ShelfShortcuts.repeats(shortcut) { return nil }
        perform(shortcut)
        return nil
    }

    private func perform(_ shortcut: ShelfShortcut) {
        switch shortcut {
        case .quit:
            NSApp.terminate(nil)
        case .newPinboard:
            store.previewID = nil
            store.requestNewBoard()
        case .settings:
            openSettings()
        case .favorite:
            if let clip = store.selected { store.toggle(clip, on: .favorites) }
        case .copy:
            if let clip = store.selected { copyClip(clip) }
        case .focusSearch:
            store.previewID = nil
            store.searchFocusRequest += 1
        case .board(let number):
            store.previewID = nil
            store.selectBoard(number: number)
        case .clearSearch:
            store.query = ""
        case .resignFocus:
            panel.makeFirstResponder(nil)
        case .hide:
            hide()
        case .delete:
            if let clip = store.selected { store.delete(clip) }
        case .preview:
            store.previewID = store.previewID == nil ? store.selected?.id : nil
        case .move(let delta):
            store.move(delta)
        case .paste:
            if let clip = store.selected { use(clip) }
        case .insert(let text):
            store.searchFocusRequest += 1
            store.query += text
        }
    }

    private func installEditMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        let quit = appMenu.addItem(withTitle: "Quit Fold", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        let appItem = main.addItem(withTitle: "Fold", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        let menu = NSMenu(title: "Edit")
        for (title, selector, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            menu.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let item = main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        item.submenu = menu
        NSApp.mainMenu = main
    }
}
