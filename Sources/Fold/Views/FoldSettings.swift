import ApplicationServices
import ServiceManagement
import Sparkle
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case capture
    case pinboards

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .capture: "Capture"
        case .pinboards: "Pinboards"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .capture: "doc.on.clipboard"
        case .pinboards: "pin"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .capture: .blue
        case .pinboards: .orange
        }
    }
}

@MainActor
final class FoldSettings: ObservableObject {
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?
    @Published private(set) var installsAutomatically = false
    @Published private(set) var canCheck = false

    init() {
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

struct FoldSettingsView: View {
    @ObservedObject var settings: FoldSettings
    @ObservedObject var store: ShelfStore
    var enablePaste: () -> Void = {}
    var frameStore: FrameStore? = nil
    @State private var page: SettingsPage
    @State private var selectedBoardID: UUID?
    @State private var creatingBoard = false
    @State private var boardName = ""
    @State private var confirmRemove = false
    @State private var automaticInsertion = UserDefaults.standard.object(forKey: "automaticInsertion") as? Bool ?? true
    @State private var axTrusted = AXIsProcessTrusted()

    init(settings: FoldSettings, store: ShelfStore, enablePaste: @escaping () -> Void = {}, frameStore: FrameStore? = nil, initialPage: SettingsPage = .general) {
        self.settings = settings
        self.store = store
        self.enablePaste = enablePaste
        self.frameStore = frameStore
        _page = State(initialValue: initialPage)
        _selectedBoardID = State(initialValue: store.history.boards.first?.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 960, minHeight: 640)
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
        .onPreferenceChange(FramePreference.self) { frameStore?.merge($0) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsPage.allCases) { item in
                Button { page = item } label: { sidebarLabel(item) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .frame(width: 200)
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
        case .pinboards: pinboards
        }
    }

    private var general: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card {
                    labeledRow(symbol: "power", title: "Open at Login") {
                        if settings.loginStatus == .requiresApproval {
                            Button("Allow") { SMAppService.openSystemSettingsLoginItems() }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Allow Fold in Login Items")
                        }
                        Toggle("Open at Login", isOn: Binding(get: { settings.loginStatus == .enabled || settings.loginStatus == .requiresApproval }, set: settings.setStartAtLogin))
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                    if let error = settings.loginError {
                        Text(error).font(.system(size: 12)).foregroundStyle(GlassInk.readable).lineLimit(1).padding(.horizontal, 14).padding(.bottom, 8)
                    }
                    hairline
                    labeledRow(symbol: "keyboard", title: "Shortcut") {
                        Text("\u{2303}\u{2325}V")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GlassInk.readable)
                    }
                    hairline
                    labeledRow(symbol: "arrow.down.doc", title: "Auto Paste") {
                        Toggle("Auto Paste", isOn: autoPaste)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
                card {
                    labeledRow(symbol: "info.circle", title: "Version") {
                        Text(settings.versionLabel).font(.system(size: 13)).foregroundStyle(GlassInk.readable).lineLimit(1)
                    }
                    hairline
                    labeledRow(symbol: "arrow.triangle.2.circlepath", title: "Auto Update") {
                        Toggle("Auto Update", isOn: Binding(get: { settings.installsAutomatically }, set: settings.setAutomaticInstallation))
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                    hairline
                    labeledRow(symbol: "checkmark.seal", title: "Updates") {
                        Button("Check", action: settings.checkNow)
                            .buttonStyle(.plain)
                            .disabled(!settings.canCheck)
                    }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(24)
        }
        .scrollIndicators(.hidden)
    }

    private var capture: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card {
                    labeledRow(symbol: "doc.on.clipboard", title: "Capture") {
                        Toggle("Capture", isOn: Binding(get: { !store.paused }, set: { store.paused = !$0 }))
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                    hairline
                    labeledRow(symbol: "clock", title: "History") {
                        Text("\(store.history.clips.count) clips · \(HistoryStats.byteLabel(store.history))")
                            .font(.system(size: 13))
                            .foregroundStyle(GlassInk.readable)
                            .lineLimit(1)
                    }
                    hairline
                    labeledRow(symbol: "trash", title: "Unpinned Clips") {
                        HStack(spacing: Metrics.labelGap) {
                            Text("\(HistoryStats.unpinnedCount(store.history))")
                                .font(.system(size: 13))
                                .foregroundStyle(GlassInk.readable)
                            Button("Clear") { store.clearUnpinned() }
                                .buttonStyle(.plain)
                                .foregroundStyle(ClearInk())
                                .accessibilityLabel("Clear")
                        }
                    }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(24)
        }
        .scrollIndicators(.hidden)
    }

    private var pinboards: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                card {
                    if store.history.boards.isEmpty {
                        labeledRow(symbol: "pin", title: "Pinboards") { EmptyView() }
                    } else {
                        ForEach(Array(store.history.boards.enumerated()), id: \.element.id) { index, board in
                            if index > 0 { hairline }
                            Button { selectedBoardID = board.id } label: {
                                labeledRow(symbol: board.id == Board.favorites.id ? "star" : "pin", title: board.name) {
                                    Text("\(store.history.clips.filter { $0.boards.contains(board.id) }.count)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(GlassInk.readable)
                                }
                            }
                            .buttonStyle(.plain)
                            .background { if selectedBoardID == board.id { Rectangle().fill(Color.primary.opacity(0.06)) } }
                            .accessibilityAddTraits(selectedBoardID == board.id ? .isSelected : [])
                        }
                    }
                }
                HStack(spacing: 4) {
                    HeaderIcon(symbol: "plus", tint: nil, label: "New Pinboard") {
                        boardName = ""
                        creatingBoard = true
                    }
                    .popover(isPresented: $creatingBoard, arrowEdge: .bottom) { newBoardForm }
                    HeaderIcon(symbol: "minus", tint: nil, label: "Remove Pinboard") { confirmRemove = true }
                        .disabled(selectedBoardID == nil || selectedBoardID == Board.favorites.id)
                }
            }
            .frame(width: 280, alignment: .topLeading)
            .reportFrame("pinboard-list", space: "settings-canvas")
            PinboardPreview(
                store: store,
                canPaste: { automaticInsertion && axTrusted },
                boardID: selectedBoardID,
                frameStore: frameStore
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(24)
        .alert("Remove this pinboard?", isPresented: $confirmRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove pinboard", role: .destructive) {
                if let id = selectedBoardID { store.removeBoard(id) }
                selectedBoardID = store.history.boards.first?.id
            }
        }
    }

    private var newBoardForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Pinboard").font(.headline)
            TextField("Board name", text: $boardName).onSubmit(createBoard)
            HStack {
                Spacer()
                Button("Cancel") { creatingBoard = false }
                Button("Create", action: createBoard).disabled(!store.canCreateBoard(named: boardName)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 254)
    }

    private var autoPaste: Binding<Bool> {
        Binding(
            get: { automaticInsertion && axTrusted },
            set: { enabled in
                automaticInsertion = enabled
                UserDefaults.standard.set(enabled, forKey: "automaticInsertion")
                axTrusted = AXIsProcessTrusted()
                if enabled { enablePaste() }
            }
        )
    }

    private func createBoard() {
        guard store.createBoard(named: boardName) else { return }
        selectedBoardID = store.boardID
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

private struct PinboardPreview: View {
    @ObservedObject var store: ShelfStore
    var canPaste: () -> Bool
    var boardID: UUID?
    var frameStore: FrameStore?

    var body: some View {
        GeometryReader { geo in
            let scale = min(1, min(max(geo.size.width, 1) / Metrics.panelWidth, max(geo.size.height, 1) / Metrics.panelHeight))
            let fitted = CGSize(width: Metrics.panelWidth * scale, height: Metrics.panelHeight * scale)
            ScrollView {
                HistorySplitView(
                    store: store,
                    canPaste: canPaste,
                    interactive: false,
                    usesBoardOverride: true,
                    boardOverride: boardID,
                    frameStore: frameStore
                )
                .frame(width: Metrics.panelWidth, height: Metrics.panelHeight)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: fitted.width, height: fitted.height, alignment: .topLeading)
                .allowsHitTesting(false)
                .focusable(false)
                .accessibilityLabel("Panel preview")
                .reportFrame("pinboard-preview", space: "settings-canvas")
                .frame(width: max(geo.size.width, fitted.width), height: max(geo.size.height, fitted.height), alignment: .topLeading)
            }
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
        }
    }
}
