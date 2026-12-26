import SwiftUI
import Carbon
import ApplicationServices
import Combine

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
    private let store: ShelfStore
    private let system: PasteSystem
    private lazy var settings = FoldSettings()
    private let settingsPresenter = SettingsWindowPresenter()
    let stackPanel = PasteStackPanelController()
    private(set) var panel: NSPanel!
    private var status: NSStatusItem!
    private var hotKey: HotKey?
    private var previousHotKey: HotKey?
    private var stackHotKey: HotKey?
    private var observers = Set<AnyCancellable>()
    private let feedback: ClipboardFeedback
    private var actionID = UUID()
    private var keyMonitor: Any?
    private var target: NSRunningApplication?
    private var outsideClickMonitor: Any?
    private var filePicker: NSOpenPanel?
    private var choosingFile: Bool { filePicker != nil }
    private var lastExternalApp: NSRunningApplication?
    private let dismissal = PanelDismissal()
    private struct StackPress {
        let entryID: UUID
        let plainText: Bool
        let app: NSRunningApplication?
        /// The pasteboard as the person left it. Fold's own writes move it along.
        var revision: Int
    }
    private var stackPresses: [StackPress] = []
    private var activeStackEntry: UUID?
    private var stackPasting = false
    /// An app reads the pasteboard some time after Command-V and never says when.
    /// Fold leaves the clip there this long before the stack replaces it. A slower app can still read the next clip.
    static let readAllowance = Duration.milliseconds(500)
    private var clipboardNeededUntil = ContinuousClock.now
    private var pastedRevision: Int?

    override convenience init() {
        self.init(store: ShelfStore(pasteboard: LibraryLocation.pasteboard), system: PasteSystem(), feedback: ClipboardFeedback())
    }

    init(store: ShelfStore, system: PasteSystem, feedback: ClipboardFeedback) {
        self.store = store
        self.system = system
        self.feedback = feedback
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
                                                         name: NSWorkspace.didActivateApplicationNotification, object: nil)
        installMainMenu()
        store.start()
        let smoke = LibraryLocation.overrideFolder(arguments: CommandLine.arguments) != nil
        if !smoke { _ = settings }
        installPanel()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status.button {
            button.target = self
            button.action = #selector(statusClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        if smoke { return }
        observeShelf()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        if launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem { show() }
    }

    func installPanel() {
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
            copy: { [weak self] in self?.use($0, copyOnly: true) },
            plainText: { [weak self] in self?.use($0, plainText: true) },
            transform: { [weak self] clip, transform in self?.use(clip, transform: transform) },
            openItem: { [weak self] clip in self?.openItem(clip) },
            pasteStackNext: { [weak self] in self?.pasteFromStack() },
            dismiss: { [weak self] in self?.hide() },
            openSettings: { [weak self] in self?.openSettings() },
            showSettingsPage: { [weak self] page in
                self?.settings.page = page
                self?.openSettings()
            },
            canPaste: { [weak self] in self?.canPaste ?? false },
            panelDismissal: dismissal
        ))
    }

    private func observeShelf() {
        store.$preferences.removeDuplicates { lhs, rhs in
            lhs.shelfShortcut == rhs.shelfShortcut
                && lhs.previousShortcut == rhs.previousShortcut
                && lhs.stackShortcut == rhs.stackShortcut
        }.combineLatest(store.$recordingShortcut.removeDuplicates())
            .sink { [weak self] preferences, recording in
                if recording {
                    self?.hotKey = nil
                    self?.previousHotKey = nil
                    self?.stackHotKey = nil
                } else {
                    self?.registerShortcuts(preferences)
                }
            }.store(in: &observers)
        store.$paused
            .combineLatest(store.$preferences.map(\.shelfShortcut).removeDuplicates(), store.$pasteStack.removeDuplicates())
            .sink { [weak self] paused, shortcut, stack in
                let label: String
                let symbol: String
                let title: String
                if paused {
                    label = "Fold · Capture paused"
                    symbol = "pause.circle.fill"
                    title = ""
                } else if stack.isActive {
                    label = stack.count > 0 ? "Fold · Paste Stack (\(stack.count))" : "Fold · Recording Paste Stack"
                    symbol = "square.stack.3d.down.right.fill"
                    title = stack.count > 0 ? " \(stack.count)" : ""
                } else {
                    label = "Fold · Clipboard history"
                    symbol = "square.stack.3d.up"
                    title = ""
                }
                self?.status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
                self?.status.button?.title = title
                self?.status.button?.toolTip = "\(label) (\(shortcut.label))"
            }.store(in: &observers)
        observeStack()
        store.$expanded.combineLatest(store.$preferences.map(\.compact).removeDuplicates())
            .sink { [weak self] expanded, compact in
                guard let self, panel.isVisible else { return }
                sizeShelf(compact: compact && !expanded, on: panel.screen)
            }.store(in: &observers)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            workspace.addObserver(self, selector: #selector(screenLocked), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenLocked),
                                                            name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    }

    func observeStack() {
        store.$stackNotice.compactMap { $0 }
            .sink { [weak self] in self?.feedback.show($0) }.store(in: &observers)
        /// @Published emits before it stores the value, and the panel reads the store.
        store.$pasteStack.removeDuplicates()
            .combineLatest(store.$history, store.$stackNotice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.stackPanel.sync(
                    store: self.store,
                    canPaste: { [weak self] in self?.canPasteFromStack ?? false },
                    pasteEntry: { [weak self] entry, plain in self?.pasteFromStack(entryID: entry.id, plainText: plain) },
                    pasteNext: { [weak self] plain in self?.pasteFromStack(plainText: plain) }
                )
            }.store(in: &observers)
    }

    private func registerShortcuts(_ preferences: ShelfPreferences) {
        hotKey = nil
        previousHotKey = nil
        stackHotKey = nil
        hotKey = HotKey(identifier: 1) { [weak self] in self?.toggle() }
        store.shortcutAvailable = hotKey?.register(preferences.shelfShortcut) == true
        if let previous = preferences.previousShortcut {
            previousHotKey = HotKey(identifier: 2) { [weak self] in self?.pastePrevious() }
            store.previousShortcutAvailable = previousHotKey?.register(previous) == true
        } else { store.previousShortcutAvailable = true }
        if let stack = preferences.stackShortcut {
            stackHotKey = HotKey(identifier: 3) { [weak self] in self?.handleStackShortcut() }
            store.stackShortcutAvailable = stackHotKey?.register(stack) == true
        } else { store.stackShortcutAvailable = true }
    }

    @objc private func screenLocked() {
        actionID = UUID()
        stackPresses = []
        store.lockPrivateClips()
        filePicker?.cancel(nil)
        filePicker = nil
        dismissPanel()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stackPanel.hide()
        store.lockPrivateClips()
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard !store.authenticating else { return }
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
        guard !store.authenticating else { return }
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
            status.menu = makeStatusMenu()
            status.button?.performClick(nil)
            status.menu = nil
        } else { toggle() }
    }

    func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var items: [(String, Selector)] = [
            ("Open Fold", #selector(show)),
            ("Settings…", #selector(openSettings)),
            ("Check for Updates…", #selector(checkForUpdates)),
            ("Lock Private Clips", #selector(lockNow))
        ]
        if store.pasteStack.count > 0 {
            items.append(("Paste Next (\(store.pasteStack.count))", #selector(pasteNextMenu)))
        }
        items.append((store.pasteStack.isRecording ? "Stop Recording Stack" : "Start Paste Stack", #selector(toggleStackMenu)))
        if store.pasteStack.isActive {
            items.append(("Clear Paste Stack", #selector(clearStackMenu)))
        }
        if !store.paused { items.append(("Pause for 15 Minutes", #selector(timedPause))) }
        items.append((store.paused ? "Resume Capture" : "Pause Capture", #selector(pauseCapture)))
        items.append(("Quit Fold", #selector(quit)))
        for (title, action) in items {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(checkForUpdates) { item.isEnabled = settings.canCheck }
        }
        return menu
    }

    @objc private func openSettings() {
        dismissPanel()
        settings.refreshLoginStatus()
        settingsPresenter.show(settings: settings, store: store, enablePaste: { [weak self] in self?.enablePaste() },
                               openBoard: { [weak self] id in self?.openBoard(id) })
    }

    @objc private func checkForUpdates() {
        dismissPanel()
        NSApp.activate()
        settings.checkNow()
    }

    @objc private func pauseCapture() { store.paused.toggle() }
    @objc private func timedPause() { store.pause(for: 15 * 60) }
    @objc private func lockNow() { store.lockPrivateClips() }
    @objc private func toggleStackMenu() {
        if !store.toggleStackRecording(), store.paused { feedback.show("Resume capture to record a Paste Stack.") }
    }
    @objc private func pasteNextMenu() { pasteFromStack() }
    @objc private func clearStackMenu() { store.clearStack() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func toggle() {
        guard !choosingFile, !store.authenticating else { return }
        if panel.isKeyWindow && panel.isVisible { hide() } else { show() }
    }

    private func openBoard(_ id: UUID) {
        settingsPresenter.window?.close()
        store.boardID = id
        show()
    }

    private func sizeShelf(compact: Bool, on screen: NSScreen?) {
        guard let bounds = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = min(compact ? Metrics.compactWidth : Metrics.panelWidth, bounds.width - 24)
        let height = min(compact ? Metrics.compactHeight : Metrics.panelHeight, bounds.height - 24)
        panel.setFrame(NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                              width: width, height: height), display: true)
    }

    /// Presents the shelf without activating Fold, so the frontmost editor keeps typing context until dismiss.
    @objc private func show() {
        guard !choosingFile, !store.authenticating else { return }
        dismissal.reset()
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        target = lastExternalApp
        store.destinationName = target?.localizedName
        store.capture()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        store.closeShelf()
        sizeShelf(compact: store.isCompact, on: screen)
        store.query = ""
        store.selection = nil
        store.openCount += 1
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, !store.authenticating else { return }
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
        store.closeShelf()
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

    private var canPaste: Bool { allowsInsertion && target?.isTerminated == false && system.isTrusted() }

    private var stackDestinationApp: NSRunningApplication? {
        if let front = system.frontmostApp(), front != .current, !front.isTerminated {
            return front
        }
        if panel?.isVisible == true, let target, !target.isTerminated {
            return target
        }
        return nil
    }

    private var canPasteFromStack: Bool {
        allowsInsertion && stackDestinationApp != nil && system.isTrusted()
    }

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
        let request = actionID
        filePicker = picker
        defer { filePicker = nil }
        let accepted = picker.runModal() == .OK
        guard request == actionID else { return nil }
        if !accepted && panel.isVisible { panel.makeKeyAndOrderFront(nil) }
        return accepted ? picker.url : nil
    }

    func pastePrevious() {
        guard !choosingFile, !store.authenticating else { return }
        if panel.isVisible { return }
        store.capture()
        guard let app = system.frontmostApp(), app != .current,
              let previous = store.previousClip else {
            show()
            store.message("Choose a clip from history. The previous copy is unknown.")
            return
        }
        target = app
        use(previous, previous: true)
    }

    private func openItem(_ clip: Clip) {
        guard !clip.isPrivate, !store.authenticating, !choosingFile else { return }
        guard !stackPasting else {
            feedback.show("Paste Stack is still pasting. Try again.")
            return
        }
        switch clip.kind {
        case .link:
            guard let url = store.linkURL(for: clip) else {
                store.message("Couldn’t open this link.")
                return
            }
            dismissPanel()
            NSWorkspace.shared.open(url)
        case .files:
            let urls = store.existingFileURLs(for: clip)
            guard !urls.isEmpty else {
                store.message("The original file is unavailable.")
                return
            }
            dismissPanel()
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        default:
            break
        }
    }

    /// The shortcut only pastes. Recording starts from the shelf or the menu bar, so one press too many cannot start it.
    func handleStackShortcut() {
        pasteFromStack()
    }

    /// Reserve a specific slot at press time. A later clear, reorder or refill cannot redirect this paste.
    func pasteFromStack(entryID: UUID? = nil, plainText: Bool = false) {
        guard !choosingFile, stackPasting || !store.authenticating else { return }
        /// Check even held presses now. A cut can finish on the same revision before the press runs.
        store.capture()
        guard !store.copyPending else {
            feedback.show("Clipboard changed. Try again.")
            return
        }
        guard store.nextStackEntry != nil else {
            if stackPasting { return }
            if store.pasteStack.isRecording {
                store.stopStackRecording()
                feedback.show("Paste Stack stopped")
            } else {
                feedback.show("Paste Stack is empty.")
            }
            return
        }
        let reserved = Set(stackPresses.map(\.entryID))
        guard let next = store.stackEntries.first(where: {
            (entryID == nil || $0.id == entryID) && $0.id != activeStackEntry && !reserved.contains($0.id)
        }) else { return }
        stackPresses.append(StackPress(
            entryID: next.id, plainText: plainText,
            app: allowsInsertion && system.isTrusted() ? stackDestinationApp : nil,
            revision: store.currentRevision
        ))
        guard !stackPasting else { return }
        stackPasting = true
        Task { @MainActor in
            while !stackPresses.isEmpty {
                await waitUntilClipboardIsRead()
                guard !stackPresses.isEmpty else { break }
                let press = stackPresses.removeFirst()
                activeStackEntry = press.entryID
                let problem = await pasteStackPress(press)
                activeStackEntry = nil
                if let problem {
                    stackPresses = []
                    feedback.show(problem)
                }
                await waitUntilClipboardIsRead()
                if let pastedRevision, pastedRevision != store.currentRevision {
                    stackPresses.removeAll { $0.revision != store.currentRevision }
                    feedback.show("Clipboard changed. Check the last paste.")
                }
                pastedRevision = nil
            }
            stackPasting = false
        }
    }

    private func waitUntilClipboardIsRead() async {
        /// Paste Previous can extend the deadline when its destination becomes active.
        while !Task.isCancelled, ContinuousClock.now < clipboardNeededUntil {
            try? await Task.sleep(until: clipboardNeededUntil, clock: .continuous)
        }
    }

    /// Returns what went wrong, if anything. The entry leaves the stack only once Command-V is posted.
    private func pasteStackPress(_ press: StackPress) async -> String? {
        guard let queued = store.stackEntries.first(where: { $0.id == press.entryID }) else { return nil }
        let request = UUID()
        actionID = request
        store.conceal()
        var grant: PrivateGrant?
        if queued.clip.isPrivate {
            let reason = press.app == nil
                ? "Copy a private clip from Paste Stack."
                : "Paste a private clip from Paste Stack into \(press.app?.localizedName ?? "the active app")."
            grant = await store.authorize(queued.clip, reason: reason)
            guard grant != nil else { return "Private clip stayed locked." }
        }
        guard actionID == request, isQueued(queued.id) else { return nil }
        store.capture()
        guard !store.copyPending, store.currentRevision == press.revision else { return "Clipboard changed. Try again." }
        if let app = press.app, let front = system.frontmostApp(), front != .current, front != app {
            return "The active app changed. Try again."
        }
        guard store.restore(queued.clip, grant: grant, plainText: press.plainText, canPublish: {
            actionID == request && isQueued(queued.id) && store.currentRevision == press.revision
        }, authorizeFile: authorizeFile) else {
            return "Couldn’t restore the queued clip."
        }
        let revision = store.lastChange
        guard store.currentRevision == revision else { return "Clipboard changed. Try again." }
        for index in stackPresses.indices where stackPresses[index].revision == press.revision {
            stackPresses[index].revision = revision
        }
        store.stopStackRecording()
        guard let app = press.app else {
            store.consumeStackEntry(entryID: queued.id)
            let left = store.pasteStack.count
            feedback.show(left == 0 ? "Copied · Paste Stack complete" : "Copied · \(left) left")
            return nil
        }
        if panel.isVisible {
            target = app
            hide()
        }
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(45))
            guard store.currentRevision == revision else { return "Clipboard changed. Try again." }
            guard actionID == request, isQueued(queued.id) else { return nil }
            guard store.canDeliver(queued.clip) else { return "Clip changed. Try again." }
            guard !app.isTerminated, allowsInsertion, system.isTrusted() else { break }
            guard system.frontmostApp()?.processIdentifier == app.processIdentifier else { continue }
            guard system.postPaste(app) else { break }
            clipboardNeededUntil = .now.advanced(by: Self.readAllowance)
            pastedRevision = revision
            store.consumeStackEntry(entryID: queued.id)
            if store.pasteStack.count == 0 { feedback.show("Paste Stack complete") }
            return nil
        }
        return "Couldn’t paste. Try again."
    }

    private func isQueued(_ entryID: UUID) -> Bool {
        store.pasteStack.entries.contains { $0.id == entryID }
    }

    private func use(_ clip: Clip, copyOnly: Bool = false, plainText: Bool = false, transform: ClipTransform? = nil, previous: Bool = false) {
        guard !store.authenticating, !choosingFile else { return }
        let destination = !copyOnly && canPaste ? target : nil
        let explainCopy = !canPaste && !UserDefaults.standard.bool(forKey: "explainedCopy")
        let revision = store.currentRevision
        let selection = store.selected?.storageID
        guard !stackPasting else {
            feedback.show("Paste Stack is still pasting. Try again.")
            return
        }
        let request = UUID()
        actionID = request
        store.conceal()
        Task { @MainActor in
            await waitUntilClipboardIsRead()
            guard actionID == request, previous || (panel.isVisible && selection == store.selected?.storageID) else { return }
            guard revision == store.currentRevision else {
                feedback.show("Clipboard changed. Try again.")
                return
            }
            var grant: PrivateGrant?
            if clip.isPrivate {
                let reason = destination == nil ? "Copy a private clip with Fold." : "Paste a private clip into \(destination?.localizedName ?? "the previous app")."
                grant = await store.authorize(clip, reason: reason)
                guard grant != nil else {
                    if panel.isVisible { panel.makeKeyAndOrderFront(nil) }
                    return
                }
            }
            guard actionID == request, previous || (panel.isVisible && selection == store.selected?.storageID) else { return }
            guard revision == store.currentRevision, !previous || store.previousClip?.id == clip.id else {
                feedback.show("Clipboard changed. Try again.")
                return
            }
            if let destination, let front = system.frontmostApp(), front != .current, front != destination {
                feedback.show("The active app changed. Try again.")
                return
            }
            guard store.restore(clip, grant: grant, plainText: plainText, transform: transform, canPublish: {
                actionID == request && store.currentRevision == revision
            }, authorizeFile: authorizeFile) else {
                if previous { feedback.show("Couldn’t restore the previous clip.") }
                return
            }
            let written = store.lastChange
            if !previous { hide() }
            if let destination {
                pasteWhenActive(destination, clip: clip, revision: written, attempts: 12)
            } else {
                feedback.show(explainCopy ? "Copied. Press ⌘V to paste." : "Copied")
                if explainCopy { UserDefaults.standard.set(true, forKey: "explainedCopy") }
            }
        }
    }

    private func pasteWhenActive(_ app: NSRunningApplication, clip: Clip, revision: Int, attempts: Int) {
        clipboardNeededUntil = .now.advanced(by: Self.readAllowance)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
            guard let self, store.currentRevision == revision else { return }
            guard store.canDeliver(clip) else {
                feedback.show("Clip changed. Try again.")
                return
            }
            guard system.frontmostApp()?.processIdentifier == app.processIdentifier else {
                if attempts > 1 && !app.isTerminated { pasteWhenActive(app, clip: clip, revision: revision, attempts: attempts - 1) }
                else { feedback.show("Copied. Press ⌘V to paste.") }
                return
            }
            guard !app.isTerminated, allowsInsertion, system.isTrusted(), system.postPaste(app) else {
                feedback.show("Copied. Press ⌘V to paste.")
                return
            }
            clipboardNeededUntil = .now.advanced(by: Self.readAllowance)
        }
    }

    private func enablePaste() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        store.message(AXIsProcessTrustedWithOptions(options) ? "Automatic insertion is enabled" : "Allow Fold in System Settings → Privacy & Security → Accessibility")
    }

    func handle(_ event: NSEvent) -> NSEvent? {
        guard !choosingFile, !store.authenticating, !store.actionMenuOpen, panel.isVisible, panel.attachedSheet == nil,
              event.window === panel || (event.window == nil && panel.isKeyWindow) else { return event }
        let editing = (panel.firstResponder as? NSTextView)?.isFieldEditor == true
        if store.expanded && !editing && event.keyCode == kVK_Escape {
            store.expanded = false
            return nil
        }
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
            if let clip = store.selected { use(clip, copyOnly: true) }
        case .plainText:
            if let clip = store.selected, let alternate = clip.alternateTransform {
                use(clip, transform: alternate)
            }
        case .actions:
            if store.selected != nil { store.actionMenuOpen = true }
        case .openItem:
            if let clip = store.selected, clip.canOpenExternally { openItem(clip) }
        case .enqueueStack:
            if let clip = store.selected { store.enqueueInStack(clip) }
        case .undo:
            store.undoDelete()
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
            if let clip = store.selected {
                if let board = store.history.boards.first(where: { $0.id == store.boardID }) {
                    store.toggle(clip, on: board)
                } else { store.delete(clip) }
            }
        case .preview:
            if let clip = store.selected { store.togglePreview(for: clip) }
        case .move(let delta):
            store.move(delta)
        case .paste:
            if let clip = store.selected { use(clip) }
        case .insert(let text):
            store.searchFocusRequest += 1
            store.query += text
        }
    }

    private func installMainMenu() {
        MainMenu.install(
            on: NSApplication.shared,
            target: self,
            actions: MainMenu.Actions(
                checkForUpdates: #selector(checkForUpdates),
                openSettings: #selector(openSettings),
                quit: #selector(quit)
            )
        )
    }
}

extension FoldDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates) {
            return settings.canCheck
        }
        return true
    }
}
