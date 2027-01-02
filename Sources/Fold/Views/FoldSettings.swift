import ApplicationServices
import ServiceManagement
import Sparkle
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case capture
    case privacy
    case pinboards

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .capture: "Capture"
        case .privacy: "Private Clips"
        case .pinboards: "Pinboards"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .capture: "doc.on.clipboard"
        case .privacy: "lock.fill"
        case .pinboards: "pin"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .capture: .blue
        case .privacy: .purple
        case .pinboards: .orange
        }
    }
}

@MainActor
final class FoldSettings: ObservableObject {
    @Published var page = SettingsPage.general
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?
    @Published private(set) var installsAutomatically = false
    @Published private(set) var canCheck = false

    init() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let updater = controller.updater
        if updater.automaticallyChecksForUpdates && !updater.automaticallyDownloadsUpdates {
            updater.automaticallyChecksForUpdates = false
        }
        controller.startUpdater()
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$installsAutomatically)
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    func refreshLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    func setStartAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        refreshLoginStatus()
    }

    func setAutomaticInstallation(_ enabled: Bool) {
        let updater = controller.updater
        if enabled {
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = true
        } else {
            updater.automaticallyDownloadsUpdates = false
            updater.automaticallyChecksForUpdates = false
        }
    }

    func checkNow() { controller.checkForUpdates(nil) }

    var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return version.isEmpty ? "Fold" : version
    }
}

enum SettingsChrome {
    static let sidebar: CGFloat = 174
    static let pagePadding: CGFloat = 24
    static let minHeight: CGFloat = 490
    static let minWidth: CGFloat = 690
}

struct FoldSettingsView: View {
    @ObservedObject var settings: FoldSettings
    @ObservedObject var store: ShelfStore
    var enablePaste: () -> Void = {}
    var openBoard: (UUID) -> Void = { _ in }
    var frameStore: FrameStore? = nil
    private var page: SettingsPage { settings.page }
    @State private var selectedBoardID: UUID?
    @State private var creatingBoard = false
    @State private var boardName = ""
    @State private var confirmRemove = false
    @State private var renamingBoard: Board?
    @State private var addingClips: Board?
    @State private var shortcutWarning: String?
    @State private var clearing: ClearScope?
    @State private var pendingChange: RetentionChange?
    @State private var automaticInsertion = UserDefaults.standard.object(forKey: "automaticInsertion") as? Bool ?? true
    @State private var axTrusted = AXIsProcessTrusted()

    init(settings: FoldSettings, store: ShelfStore, enablePaste: @escaping () -> Void = {}, openBoard: @escaping (UUID) -> Void = { _ in }, frameStore: FrameStore? = nil, initialPage: SettingsPage? = nil) {
        self.settings = settings
        self.store = store
        self.enablePaste = enablePaste
        self.openBoard = openBoard
        self.frameStore = frameStore
        if let initialPage { settings.page = initialPage }
        _selectedBoardID = State(initialValue: store.history.boards.first?.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                if let notice = store.notice {
                    Text(notice)
                        .font(.callout).foregroundStyle(GlassInk.readable)
                        .padding(.horizontal, 24).padding(.top, 12)
                }
                detail
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: SettingsChrome.minWidth, minHeight: SettingsChrome.minHeight)
        .coordinateSpace(name: "settings-canvas")
        .onAppear {
            settings.refreshLoginStatus()
            axTrusted = AXIsProcessTrusted()
            if selectedBoardID == nil { selectedBoardID = store.history.boards.first?.id }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            settings.refreshLoginStatus()
            axTrusted = AXIsProcessTrusted()
        }
        .collectFrames(in: frameStore)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsPage.allCases) { item in
                Button { settings.page = item } label: { sidebarLabel(item) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .frame(width: SettingsChrome.sidebar)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.04))
    }

    private func sidebarLabel(_ item: SettingsPage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [item.color, item.color.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                }
            Text(item.title)
                .font(.system(size: 13, weight: page == item ? .semibold : .regular))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background {
            if page == item {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.10))
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general: general
        case .capture: capture
        case .privacy: privacy
        case .pinboards: pinboards
        }
    }

    private func pageContent<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.title2.bold())
                content()
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(SettingsChrome.pagePadding)
            .frame(maxWidth: .infinity)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .lineSpacing(2)
            .foregroundStyle(GlassInk.readable)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.bottom, 12)
    }

    private var general: some View {
        pageContent("General") {
            card {
                labeledRow(symbol: "power", title: "Open at Login") {
                    if settings.loginStatus == .requiresApproval {
                        Button("Allow") { SMAppService.openSystemSettingsLoginItems() }
                            .accessibilityLabel("Allow Fold in Login Items")
                    }
                    Toggle("Open at Login", isOn: Binding(get: { settings.loginStatus == .enabled || settings.loginStatus == .requiresApproval }, set: settings.setStartAtLogin))
                        .toggleStyle(.switch).labelsHidden()
                }
                if let error = settings.loginError { caption(error) }
                hairline
                labeledRow(symbol: "sidebar.right", title: "Compact Shelf") {
                    Toggle("Compact Shelf", isOn: $store.preferences.compact).toggleStyle(.switch).labelsHidden()
                }
                caption("Start with search and a list. Press Space to show or hide the preview.")
                hairline
                labeledRow(symbol: "arrow.down.doc", title: "Auto Paste") {
                    if automaticInsertion && !axTrusted {
                        Button("Allow Accessibility…", action: enablePaste)
                    }
                    Toggle("Auto Paste", isOn: autoPaste).toggleStyle(.switch).labelsHidden()
                }
                if automaticInsertion && axTrusted {
                    caption("Return pastes into the previous app. Command-C only copies.")
                } else if automaticInsertion {
                    caption("Return copies. Press ⌘V to paste. To paste directly, allow Fold in Privacy & Security → Accessibility.")
                } else {
                    caption("Return copies the selected clip. Press ⌘V to paste.")
                }
            }
            shortcutCard
            card {
                labeledRow(symbol: "arrow.triangle.2.circlepath", title: "Automatic Updates") {
                    Toggle("Automatic Updates", isOn: Binding(get: { settings.installsAutomatically }, set: settings.setAutomaticInstallation))
                        .toggleStyle(.switch).labelsHidden()
                }
                hairline
                labeledRow(symbol: "info.circle", title: "Fold \(settings.versionLabel)") {
                    Button("Check for Updates…", action: settings.checkNow)
                        .disabled(!settings.canCheck)
                }
            }
        }
    }

    private enum ShortcutSlot {
        case shelf
        case previous
        case stack
    }

    private var shortcutCard: some View {
        card {
            labeledRow(symbol: "keyboard", title: "Open Fold") {
                if store.preferences.shelfShortcut != .shelf {
                    Button("Reset") {
                        if GlobalShortcut.shelf.conflicts(with: store.preferences.previousShortcut)
                            || GlobalShortcut.shelf.conflicts(with: store.preferences.stackShortcut) {
                            shortcutWarning = "Another Fold shortcut is using the default shortcut."
                        } else {
                            store.preferences.shelfShortcut = .shelf
                            shortcutWarning = nil
                        }
                    }.buttonStyle(.plain)
                }
                recorder(.shelf)
            }
            hairline
            labeledRow(symbol: "clock.arrow.circlepath", title: "Paste Previous") {
                if store.preferences.previousShortcut != nil {
                    Button("Remove") { store.preferences.previousShortcut = nil; shortcutWarning = nil }.buttonStyle(.plain)
                }
                recorder(.previous)
            }
            hairline
            labeledRow(symbol: "square.stack.3d.down.right", title: "Paste Stack") {
                if let shortcut = store.preferences.stackShortcut, shortcut != .stack {
                    Button("Reset", action: useDefaultStackShortcut).buttonStyle(.plain)
                }
                recorder(.stack)
                Toggle("Paste Stack Shortcut", isOn: Binding(
                    get: { store.preferences.stackShortcut != nil },
                    set: { enabled in
                        if enabled {
                            useDefaultStackShortcut()
                        } else {
                            store.preferences.stackShortcut = nil
                            shortcutWarning = nil
                        }
                    }
                )).toggleStyle(.switch).labelsHidden()
            }
            if let shortcutWarning {
                caption(shortcutWarning)
            } else if !store.shortcutAvailable || !store.previousShortcutAvailable || !store.stackShortcutAvailable {
                let name = !store.shortcutAvailable ? "Open Fold" : (!store.previousShortcutAvailable ? "Paste Previous" : "Paste Stack")
                caption("\(name) is unavailable. Choose a shortcut that another app isn’t using.")
            } else {
                caption("Paste Previous restores the clip you just replaced. Turn on the Paste Stack shortcut to paste the next queued clip from any app. Private clips still require authentication.")
            }
        }
    }

    private func useDefaultStackShortcut() {
        shortcutWarning = store.preferences.useDefaultStackShortcut() ? nil : "Another Fold shortcut is using the default shortcut."
    }

    private func recorder(_ slot: ShortcutSlot) -> some View {
        let label: String
        let current: GlobalShortcut?
        let others: [GlobalShortcut]
        switch slot {
        case .shelf:
            label = "Open Fold shortcut"
            current = store.preferences.shelfShortcut
            others = [store.preferences.previousShortcut, store.preferences.stackShortcut].compactMap { $0 }
        case .previous:
            label = "Paste Previous shortcut"
            current = store.preferences.previousShortcut
            others = [store.preferences.shelfShortcut, store.preferences.stackShortcut].compactMap { $0 }
        case .stack:
            label = "Paste Stack shortcut"
            current = store.preferences.stackShortcut
            others = [store.preferences.shelfShortcut, store.preferences.previousShortcut].compactMap { $0 }
        }
        return ShortcutRecorder(
            label: label,
            shortcut: current,
            conflicts: others,
            apply: { value in
                switch slot {
                case .shelf: store.preferences.shelfShortcut = value
                case .previous: store.preferences.previousShortcut = value
                case .stack: store.preferences.stackShortcut = value
                }
            },
            changed: { store.recordingShortcut = $0 },
            warn: { shortcutWarning = $0 },
            isAvailable: {
                switch slot {
                case .shelf: store.shortcutAvailable
                case .previous: store.previousShortcutAvailable
                case .stack: store.stackShortcutAvailable
                }
            }
        )
        .frame(width: 194, height: 28)
    }

    private var capture: some View {
        pageContent("Capture") {
            card {
                labeledRow(symbol: "doc.on.clipboard", title: "Save Clipboard History") {
                    if !store.paused {
                        Menu("Pause") {
                            Button("For 15 Minutes") { store.pause(for: 900) }
                            Button("For 1 Hour") { store.pause(for: 3_600) }
                        }.fixedSize()
                    }
                    Toggle("Save Clipboard History", isOn: Binding(get: { !store.paused }, set: { store.paused = !$0 }))
                        .toggleStyle(.switch).labelsHidden()
                }
                if store.captureDenied {
                    caption("Clipboard access is off. Allow Fold in System Settings → Privacy & Security → Paste from Other Apps.")
                    Button("Open System Settings…") {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
                            NSWorkspace.shared.openApplication(at: url, configuration: .init())
                        }
                    }.padding(.bottom, 12)
                } else if let date = store.resumeDate {
                    caption("Capture resumes at \(date.formatted(date: .omitted, time: .shortened)). Copies made while paused stay out of history.")
                } else if store.paused {
                    caption("Capture is paused until you turn it back on.")
                }
                hairline
                labeledRow(symbol: "text.viewfinder", title: "Search Text in Images") {
                    Toggle("Search Text in Images", isOn: $store.preferences.recognizeText)
                        .toggleStyle(.switch).labelsHidden()
                }
                caption("Recognize text on this Mac. Fold skips private images and removes recognized text when you turn this off.")
                hairline
                labeledRow(symbol: "text.magnifyingglass", title: "Search by Meaning") {
                    Toggle("Search by Meaning", isOn: $store.preferences.semanticSearch)
                        .toggleStyle(.switch).labelsHidden()
                }
                caption(store.semanticUnavailable
                    ? "English embeddings are unavailable on this Mac. Keyword search excludes private clips while this is on."
                    : "Experimental English search and topic labels for recent clips. Private clips stay out of search. Turning this off clears the in-memory index.")
            }
            historyCard
            card {
                labeledRow(symbol: "minus.circle", title: "Excluded Apps") {
                    Button("Add App…", action: addExcludedApp)
                }
                caption("Ignore new copies when one of these apps is in front. Switching apps immediately after copying can affect detection.")
                ForEach(store.preferences.excludedApps.keys.sorted(), id: \.self) { bundleID in
                    hairline
                    HStack(spacing: 8) {
                        SourceIcon(bundleID: bundleID)
                        Text(store.preferences.excludedApps[bundleID] ?? bundleID).lineLimit(1)
                        Spacer()
                        Button("Remove") { store.preferences.excludedApps[bundleID] = nil }
                            .accessibilityLabel("Remove \(store.preferences.excludedApps[bundleID] ?? bundleID) from exclusions")
                    }
                    .padding(.horizontal, 14).frame(height: 42)
                }
            }
        }
        .confirmHistoryRemoval(scope: $clearing) { store.clearUnpinned($0) }
        .alert(item: $pendingChange) { change in
            let count = change.removalCount(in: store)
            return Alert(
                title: Text("Delete \(count) older \(count == 1 ? "clip" : "clips")?"),
                message: Text("This new limit applies immediately and permanently removes older unpinned clips. Pinned clips stay."),
                primaryButton: .destructive(Text("Apply Limit")) { change.apply(to: store) },
                secondaryButton: .cancel()
            )
        }
    }

    private func request(_ change: RetentionChange) {
        if change.removalCount(in: store) > 0 { pendingChange = change }
        else { change.apply(to: store) }
    }

    private var historyCard: some View {
        card {
            labeledRow(symbol: "tray.full", title: "History limit") {
                Picker("History limit", selection: Binding(get: { store.historyLimit }, set: { request(.limit($0)) })) {
                    ForEach(HistoryLimit.allCases) { limit in Text(limit.title).tag(limit) }
                }
                .labelsHidden().fixedSize()
            }
            hairline
            labeledRow(symbol: "calendar", title: "Keep Unpinned Clips") {
                Picker("Keep Unpinned Clips", selection: Binding(get: { store.preferences.retentionDays }, set: { request(.days($0)) })) {
                    Text("No age limit").tag(0)
                    Text("24 hours").tag(1)
                    ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) days").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            caption("Unpinned clips share a 256 MiB limit. Favorites and other pinned clips are exempt from all limits.")
            hairline
            HStack(spacing: 8) {
                Text("\(store.history.clips.count) clips · \(HistoryStats.byteLabel(store.history))")
                    .foregroundStyle(GlassInk.readable)
                Spacer()
                ClearLabeledButton(count: store.unpinnedCount) { clearing = ClearScope(store.history) }
                    .disabled(store.unpinnedCount == 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
        }
    }

    private func addExcludedApp() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.prompt = "Exclude"
        guard picker.runModal() == .OK else { return }
        for url in picker.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier else {
                store.message("Couldn’t identify this app.")
                continue
            }
            store.preferences.excludedApps[id] = url.deletingPathExtension().lastPathComponent
        }
    }

    private var privacy: some View {
        pageContent("Private Clips") {
            card {
                labeledRow(symbol: "lock.doc", title: "Save Private Clips") {
                    Toggle("Save Private Clips", isOn: $store.preferences.includePrivate)
                        .toggleStyle(.switch).labelsHidden()
                }
                caption(store.preferences.includePrivate
                    ? "Fold saves copies marked confidential and masks likely passwords, keys, tokens and verification codes. Detection can miss a secret. Use Make Private in Actions (⌘K) for any clip."
                    : "New copies marked confidential or recognized as sensitive will be skipped. Existing private clips stay protected.")
                hairline
                labeledRow(symbol: "eye.slash", title: "Private Previews") {
                    Text("Hidden").foregroundStyle(GlassInk.readable)
                }
                caption(store.preferences.semanticSearch
                    ? "Search by Meaning excludes private clips. Clear the search field to browse them. Reveal shows a clip for up to 15 seconds."
                    : "Search by name, source or category. Reveal shows a clip for up to 15 seconds. Copy and paste work while the preview stays hidden.")
            }
            card {
                labeledRow(symbol: "touchid", title: "Require Authentication") {
                    Picker("Require Authentication", selection: $store.preferences.sessionSeconds) {
                        Text("Every time").tag(0)
                        Text("After 30 seconds").tag(30)
                        Text("After 1 minute").tag(60)
                        Text("After 5 minutes").tag(300)
                    }.labelsHidden().fixedSize()
                }
                hairline
                labeledRow(symbol: "timer", title: "Clear Restored Clipboard") {
                    Picker("Clear Restored Clipboard", selection: $store.preferences.clipboardSeconds) {
                        Text("After 15 seconds").tag(15)
                        Text("After 30 seconds").tag(30)
                        Text("After 1 minute").tag(60)
                        Text("After 2 minutes").tag(120)
                    }.labelsHidden().fixedSize()
                }
                caption("Fold clears a private clip it restored only if the clipboard is unchanged. Your saved copy stays in history.")
                hairline
                labeledRow(symbol: "lock", title: "Lock on Sleep or Screen Lock") {
                    Button("Lock Now") {
                        store.lockPrivateClips()
                        store.message("Private clips locked.")
                    }
                }
                caption("Unlock with Touch ID or your Mac password. Fold always locks when the Mac sleeps, locks or switches users.")
            }
            Label("Fold encrypts history on this Mac using a key in your login keychain. Private clips follow the same retention rules as other clips.", systemImage: "lock.shield")
                .font(.callout).foregroundStyle(GlassInk.readable).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pinboards: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Pinboards").font(.title2.bold())
                Spacer()
                Button("New Pinboard", systemImage: "plus") {
                    boardName = ""
                    renamingBoard = nil
                    creatingBoard = true
                }
                .popover(isPresented: $creatingBoard, arrowEdge: .bottom) { boardForm }
            }
            ScrollView {
                card {
                    ForEach(Array(store.history.boards.enumerated()), id: \.element.id) { index, board in
                        if index > 0 { hairline }
                        boardRow(board, index: index)
                    }
                }
            }
            .frame(minHeight: 45, maxHeight: min(205, CGFloat(max(store.history.boards.count, 1)) * 45))
            if let board = store.history.boards.first(where: { $0.id == selectedBoardID }) {
                boardToolbar(board)
                Divider()
                boardContents(board)
            }
        }
        .frame(maxWidth: 600, maxHeight: .infinity, alignment: .topLeading)
        .reportFrame("pinboard-list", space: "settings-canvas")
        .padding(SettingsChrome.pagePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $addingClips) { board in AddClipsView(store: store, board: board) }
        .onChange(of: store.history.boards) { _, boards in
            if !boards.contains(where: { $0.id == selectedBoardID }) { selectedBoardID = boards.first?.id }
        }
        .alert("Remove this pinboard?", isPresented: $confirmRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove Pinboard", role: .destructive) {
                if let id = selectedBoardID { store.removeBoard(id) }
                selectedBoardID = store.history.boards.first?.id
            }
        } message: {
            Text("The clips stay in history. Unpinned clips follow your history limits.")
        }
    }

    private func boardRow(_ board: Board, index: Int) -> some View {
        Button { selectedBoardID = board.id } label: {
            HStack(spacing: 10) {
                Image(systemName: board.id == Board.favorites.id ? "star" : "pin")
                    .frame(width: 20)
                Text(board.name).lineLimit(1)
                Spacer()
                Text("\(store.history.clips.filter { $0.boards.contains(board.id) }.count)")
                    .monospacedDigit().foregroundStyle(GlassInk.readable)
                if index < 8 {
                    Text("⌘\(index + 2)").font(.callout).foregroundStyle(GlassInk.readable)
                        .frame(width: 36)
                }
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background { if selectedBoardID == board.id { Color.accentColor.opacity(0.13) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedBoardID == board.id ? .isSelected : [])
    }

    private func boardToolbar(_ board: Board) -> some View {
        let index = store.history.boards.firstIndex { $0.id == board.id } ?? 0
        return HStack(spacing: 6) {
            HeaderIcon(symbol: "pencil", tint: nil, label: "Rename Pinboard") {
                boardName = board.name
                renamingBoard = board
                creatingBoard = true
            }.disabled(index == 0)
            HeaderIcon(symbol: "chevron.up", tint: nil, label: "Move Pinboard Up") {
                store.moveBoard(board, by: -1)
            }.disabled(index < 2)
            HeaderIcon(symbol: "chevron.down", tint: nil, label: "Move Pinboard Down") {
                store.moveBoard(board, by: 1)
            }.disabled(index == 0 || index == store.history.boards.count - 1)
            HeaderIcon(symbol: "trash", tint: nil, label: "Remove Pinboard") {
                confirmRemove = true
            }.disabled(index == 0)
            Spacer()
            Button("Add Clips…") { addingClips = board }
                .disabled(store.history.clips.allSatisfy { $0.boards.contains(board.id) })
            Button("Open Board") { openBoard(board.id) }
        }
    }

    private func boardContents(_ board: Board) -> some View {
        let clips = store.history.clips.filter { $0.boards.contains(board.id) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Pinned in \(board.name)").font(.headline).lineLimit(1)
            if clips.isEmpty {
                Text("Add clips from History or drag them onto this pinboard in the shelf.")
                    .foregroundStyle(GlassInk.readable).fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(clips) { clip in
                            HStack(spacing: 10) {
                                ClipThumb(clip: clip, onAccent: false)
                                Text(clip.listTitle).lineLimit(1)
                                Spacer()
                                Text(clip.source).font(.caption).foregroundStyle(GlassInk.readable).lineLimit(1)
                                Button("Remove") { store.toggle(clip, on: board) }
                                    .accessibilityLabel("Remove \(clip.listTitle) from \(board.name)")
                            }
                            .padding(.horizontal, 6).frame(height: 40)
                        }
                    }
                }
            }
        }
        .reportFrame("board-contents", space: "settings-canvas")
    }

    private var boardForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(renamingBoard == nil ? "New Pinboard" : "Rename Pinboard").font(.headline)
            TextField("Board name", text: $boardName).onSubmit(saveBoard)
            HStack {
                Spacer()
                Button("Cancel") { creatingBoard = false }
                Button(renamingBoard == nil ? "Create" : "Save", action: saveBoard)
                    .disabled(!validBoardName).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 254)
    }

    private var validBoardName: Bool {
        let name = boardName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && !store.history.boards.contains {
            $0.id != renamingBoard?.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    private var autoPaste: Binding<Bool> {
        Binding(
            get: { automaticInsertion },
            set: { enabled in
                automaticInsertion = enabled
                UserDefaults.standard.set(enabled, forKey: "automaticInsertion")
                axTrusted = AXIsProcessTrusted()
                if enabled { enablePaste() }
            }
        )
    }

    private func saveBoard() {
        guard validBoardName else { return }
        if let renamingBoard {
            store.renameBoard(renamingBoard, to: boardName)
        } else {
            guard store.createBoard(named: boardName) else { return }
            selectedBoardID = store.boardID
        }
        creatingBoard = false
    }

    private func labeledRow<Trailing: View>(symbol: String, title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(GlassInk.readable)
                .frame(width: 20)
            Text(ShelfLabel.display(title))
                .font(.system(size: 13))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: Metrics.labelGap)
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background { FlatCard(radius: 14) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var hairline: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.leading, 44)
    }
}
