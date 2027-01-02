import SwiftUI

struct HoverRequest: Equatable {
    var clipID: UUID?
    var token: Int
}

private struct HoverRequestKey: EnvironmentKey {
    static let defaultValue = HoverRequest(clipID: nil, token: 0)
}

private struct HoverMirrorKey: EnvironmentKey {
    static let defaultValue: HoverMirror? = nil
}

extension EnvironmentValues {
    var hoverRequest: HoverRequest {
        get { self[HoverRequestKey.self] }
        set { self[HoverRequestKey.self] = newValue }
    }

    var hoverMirror: HoverMirror? {
        get { self[HoverMirrorKey.self] }
        set { self[HoverMirrorKey.self] = newValue }
    }
}

final class HoverMirror {
    var hoveredID: UUID?
}

struct HoverMark: Equatable {
    var hoveredID: UUID?
    var pressedID: UUID?
}

struct HoverMarkKey: PreferenceKey {
    static var defaultValue = HoverMark(hoveredID: nil, pressedID: nil)
    static func reduce(value: inout HoverMark, nextValue: () -> HoverMark) {
        value = nextValue()
    }
}

struct HistorySplitView: View {
    @ObservedObject var store: ShelfStore
    var use: (Clip) -> Void = { _ in }
    var copy: (Clip) -> Void = { _ in }
    var plainText: (Clip) -> Void = { _ in }
    var transform: (Clip, ClipTransform) -> Void = { _, _ in }
    var openItem: (Clip) -> Void = { _ in }
    var pasteStackNext: () -> Void = {}
    var dismiss: () -> Void = {}
    var openSettings: () -> Void = {}
    var showSettingsPage: (SettingsPage) -> Void = { _ in }
    var canPaste: () -> Bool = { false }
    var interactive = true
    var showsCardFill = true
    var solid = false
    var frameStore: FrameStore? = nil
    var panelDismissal: PanelDismissal? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.hoverRequest) private var hoverRequest
    @Environment(\.hoverMirror) private var hoverMirror
    @State private var hoveredID: UUID?
    @State private var pressedID: UUID?
    @State private var creatingBoard = false
    @State private var boardName = ""
    @State private var clipToRename: Clip?
    @State private var clipToUnprotect: Clip?
    @State private var clipName = ""
    @State private var boardPendingRemoval: Board?
    @State private var addingToBoard: Board?
    @State private var clearing: ClearScope?

    private var activeBoardID: UUID? { store.boardID }
    private var displayed: [Clip] { store.visible }
    private var compact: Bool { interactive && store.isCompact }
    private var canInsert: Bool { interactive && canPaste() }
    private var board: Board? { store.history.boards.first { $0.id == activeBoardID } }
    private var insertionTitle: String { Clip.insertionTitle(canPaste: canInsert, destination: store.destinationName) }
    private var selectedClip: Clip? { store.selected }
    private var newName: String { boardName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 14)
                    .padding(.vertical, compact ? 10 : 12)
                if interactive { statusLine }
                if let selectedClip {
                    if compact {
                        historyList(displayed, selected: selectedClip.id)
                            .padding(.horizontal, 4)
                        compactFooter(selectedClip)
                    } else {
                        HStack(spacing: 12) {
                            historyList(displayed, selected: selectedClip.id)
                                .frame(width: listWidth(in: geo.size.width))
                            card(for: selectedClip, popout: false)
                        }
                        .padding([.horizontal, .bottom], 12)
                        .popover(isPresented: Binding(get: { interactive && store.previewID == selectedClip.id }, set: { shown in
                            if !shown { store.previewID = nil }
                        })) {
                            card(for: selectedClip, popout: true)
                                .frame(width: 530, height: 390)
                                .onExitCommand { store.previewID = nil }
                        }
                    }
                } else {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .reportFrame("panel")
            .onChange(of: geo.size) { previous, next in
                guard previous.width > 1, previous.height > 1 else { return }
                if abs(previous.width - next.width) > 4 || abs(previous.height - next.height) > 4 {
                    clearHover()
                }
            }
            .onChange(of: displayed.map(\.id)) { _, _ in
                clearHover()
            }
        }
        .coordinateSpace(name: "fold-canvas")
        .collectFrames(in: frameStore)
        .preference(key: HoverMarkKey.self, value: HoverMark(hoveredID: hoveredID, pressedID: pressedID))
        .onChange(of: hoverRequest) { _, request in
            guard request.token > 0, let clipID = request.clipID else { return }
            showHover(clipID)
        }
        .onChange(of: hoveredID) { _, id in
            hoverMirror?.hoveredID = id
        }
        .task(id: hoverRequest.token) {
            guard hoverRequest.token > 0, let clipID = hoverRequest.clipID else { return }
            showHover(clipID)
        }
        .panelGlass(solid: solid)
        .mask(RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous))
        .background { if interactive { PanelCorners() } }
        .background {
            PanelIdentityMarker()
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier(PanelChrome.identifier)
        .onChange(of: store.boardID) { _, _ in clearHover() }
        .onChange(of: store.query) { _, _ in clearHover() }
        .onChange(of: store.openCount) { _, _ in
            clearHover()
            creatingBoard = false
        }
        .onChange(of: store.createBoardRequest) { _, _ in
            guard interactive else { return }
            boardName = ""
            creatingBoard = true
        }
        .onChange(of: creatingBoard) { _, open in
            panelDismissal?.setBoardPopover(open)
        }
        .sheet(item: $addingToBoard) { board in AddClipsView(store: store, board: board) }
        .sheet(item: $clipToRename) { clip in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Clip").font(.headline)
                TextField("Clip name", text: $clipName)
                if clip.isPrivate {
                    Text(Clip.safePrivateName(clipName) ? "This name is visible in history and search. Leave out sensitive details." : "That name looks sensitive. Choose a different name.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { clipToRename = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") { rename(clip) }.keyboardShortcut(.defaultAction)
                        .disabled(clip.isPrivate && !Clip.safePrivateName(clipName))
                }
            }
            .padding(20)
            .frame(width: 320)
        }
        .confirmHistoryRemoval(scope: $clearing) { scope in
            if store.canClearFromShelf { store.clearUnpinned(scope) }
        }
        .alert("Remove protection?", isPresented: Binding(
            get: { clipToUnprotect != nil }, set: { if !$0 { clipToUnprotect = nil } }
        ), presenting: clipToUnprotect) { clip in
            Button("Cancel", role: .cancel) {}
            Button("Remove Protection", role: .destructive) { Task { await store.removeProtection(clip) } }
        } message: { _ in
            Text("This clip will be visible in previews and search after you authenticate.")
        }
        .alert("Remove this pinboard?", isPresented: removalPresented) {
            Button("Cancel", role: .cancel) { boardPendingRemoval = nil }
            Button("Remove pinboard", role: .destructive) {
                if let board = boardPendingRemoval { store.removeBoard(board.id) }
                boardPendingRemoval = nil
            }
        } message: {
            Text("The clips will stay in history. Unpinned clips follow your history limits.")
        }
    }

    private func showHover(_ id: UUID) {
        hoveredID = id
        pressedID = nil
        hoverMirror?.hoveredID = id
    }

    private func clearHover() {
        hoveredID = nil
        pressedID = nil
        hoverMirror?.hoveredID = nil
    }

    private var removalPresented: Binding<Bool> {
        Binding(get: { boardPendingRemoval != nil }, set: { if !$0 { boardPendingRemoval = nil } })
    }

    @ViewBuilder private var header: some View {
        Group {
            if compact {
                VStack(spacing: 8) {
                    HStack(spacing: Metrics.labelGap) {
                        search
                        controls
                    }
                    boards
                }
            } else {
                HStack(spacing: Metrics.labelGap) {
                    boards
                    search
                    if interactive && store.canClearFromShelf {
                        ClearLabeledButton(count: store.unpinnedCount) { clearing = ClearScope(store.history) }
                    }
                    controls
                }
            }
        }
        .popover(isPresented: $creatingBoard, arrowEdge: .bottom) { newBoardForm }
    }

    private var boards: some View {
        BoardChipBar(
            boards: store.history.boards,
            selected: activeBoardID,
            onSelect: { board in if interactive { store.boardID = board } },
            onCreate: {
                guard interactive else { return }
                boardName = ""
                creatingBoard = true
            },
            onRemove: { board in
                guard interactive, board.id != Board.favorites.id else { return }
                boardPendingRemoval = board
            },
            onAdd: { board in addingToBoard = board },
            onDrop: { id, board in if interactive { store.add(id, to: board) } }
        )
    }

    @ViewBuilder private var controls: some View {
        if interactive, !compact, let clip = selectedClip {
            if store.preferences.compact && store.expanded {
                HeaderIcon(symbol: "sidebar.right", tint: nil, label: "Collapse Preview") { store.expanded = false }
            }
            HeaderIcon(symbol: "list.bullet", tint: nil, label: "Clip Actions") { store.actionMenuOpen = true }
                .background { ActionMenuAnchor(presented: $store.actionMenuOpen) { actions(clip) } }
                .accessibilityHint("Command K")
        }
        HeaderIcon(
            symbol: store.pasteStack.isActive ? "square.stack.3d.down.right.fill" : "square.stack.3d.down.right",
            tint: store.pasteStack.isRecording ? StatusInk.attention(scheme) : (store.pasteStack.count > 0 ? SolidAccent.fill : nil),
            label: store.pasteStack.isRecording ? "Stop Paste Stack" : "Paste Stack"
        ) {
            guard interactive else { return }
            _ = store.toggleStackRecording()
        }
        .overlay(alignment: .topTrailing) {
            if store.pasteStack.count > 0 {
                Text("\(store.pasteStack.count)")
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 14, minHeight: 14)
                    .background(Capsule().fill(SolidAccent.fill))
                    .offset(x: 3, y: -2)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            if store.pasteStack.count > 0 {
                Button("Paste Next (\(store.pasteStack.count))", action: pasteStackNext)
            }
            Button(store.pasteStack.isRecording ? "Stop Recording" : "Record Copies") {
                _ = store.toggleStackRecording()
            }
            Button("Switch to \(store.pasteStack.order.toggled.title)") {
                store.toggleStackOrder()
            }
            if store.pasteStack.isActive {
                Divider()
                Button("Clear Paste Stack", role: .destructive) { store.clearStack() }
            }
        }
        .reportFrame("stack")
        HeaderIcon(symbol: store.paused ? "play.fill" : "pause.fill", tint: store.paused ? StatusInk.attention(scheme) : nil, label: store.paused ? "Resume Capture" : "Pause Capture") {
            guard interactive else { return }
            store.paused.toggle()
        }
        .contextMenu {
            if !store.paused {
                Button("Pause for 15 Minutes") { store.pause(for: 900) }
                Button("Pause for 1 Hour") { store.pause(for: 3_600) }
            } else {
                Button("Resume Capture") { store.paused = false }
            }
        }
        .reportFrame("pause")
        HeaderIcon(symbol: "gearshape", tint: nil, label: "Settings") {
            guard interactive else { return }
            openSettings()
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let notice = store.notice {
            banner(notice, symbol: "info.circle") {
                Button("Dismiss") { store.notice = nil }
            }
        } else if store.undoItem != nil {
            banner("Clip deleted from history and pinboards.", symbol: "trash") {
                Button("Undo  ⌘Z") { store.undoDelete() }
            }
        } else if store.captureDenied && !store.history.clips.isEmpty {
            banner("Clipboard access is off. Fold can’t save new copies.", symbol: "exclamationmark.circle") {
                Button("Settings…") { showSettingsPage(.capture) }
            }
        } else if store.paused && !store.history.clips.isEmpty {
            let label = store.resumeDate.map { "Capture paused until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Clipboard capture is paused."
            banner(label, symbol: "pause.circle") { Button("Resume") { store.paused = false } }
        } else if !store.shortcutAvailable || !store.previousShortcutAvailable || !store.stackShortcutAvailable {
            banner("A shortcut is in use by another app.", symbol: "exclamationmark.circle") {
                Button("Change Shortcut…") { showSettingsPage(.general) }
            }
        }
    }

    private func banner(_ message: String, symbol: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(AttentionInk())
            Text(message).font(.system(size: 12)).foregroundStyle(GlassInk.readable)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            action().controlSize(.small)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
    }

    private func compactFooter(_ clip: Clip) -> some View {
        HStack(spacing: 12) {
            Button("Preview", systemImage: "sidebar.right") { store.togglePreview(for: clip) }
                .buttonStyle(.plain)
                .foregroundStyle(GlassInk.readable)
            Text("Space").font(.caption).foregroundStyle(GlassInk.readable)
            Spacer()
            Button("Actions  ⌘K") { store.actionMenuOpen = true }
                .buttonStyle(.plain)
                .background { ActionMenuAnchor(presented: $store.actionMenuOpen) { actions(clip) } }
            PasteButton(title: insertionTitle, action: canInsert ? { use(clip) } : { copy(clip) })
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
    }

    private func card(for clip: Clip, popout: Bool) -> some View {
        let revealed = interactive && (store.previewID == nil || popout) && store.revealed?.storageID == clip.storageID
        let unpin: (() -> Void)? = board.map { target in { store.toggle(clip, on: target) } }
        let recognizedAction: (() -> Void)? = (!clip.isPrivate && clip.kind == .image && clip.hasRecognizedText) ? {
            if interactive { transform(clip, .recognizedText) }
        } : nil
        let linkAction: (() -> Void)? = (!clip.isPrivate && clip.kind == .link) ? {
            if interactive { openItem(clip) }
        } : nil
        return ClipCard(
            clip: clip,
            topic: store.topic(for: clip),
            query: interactive ? store.query : "",
            canPaste: canInsert,
            drawsFill: popout || showsCardFill,
            destination: interactive ? store.destinationName : nil,
            privatePayload: revealed ? store.revealed?.payload : nil,
            verifying: store.authenticating,
            reveal: { if interactive { Task { await store.toggleReveal(clip) } } },
            copyRecognizedText: recognizedAction,
            openLink: linkAction,
            removeFromBoard: unpin,
            inFavorites: board?.id == Board.favorites.id,
            load: { store.previewPayload(clip) },
            paste: { use(clip) },
            copy: { copy(clip) },
            favorite: { store.toggle(clip, on: .favorites) },
            delete: { store.delete(clip) }
        )
        .id("\(clip.storageID)-\(clip.isPrivate)")
    }

    @ViewBuilder private var emptyState: some View {
        if let reason = store.startupError {
            EmptyShelf(symbol: "lock.trianglebadge.exclamationmark", title: "History unavailable", detail: reason, button: "Try Again") { store.start() }
        } else if store.history.clips.isEmpty && store.captureDenied {
            EmptyShelf(symbol: "doc.on.clipboard", title: "Clipboard access is off", detail: "Allow Fold in Privacy & Security → Paste from Other Apps to save new copies.", button: "Open Settings…") { showSettingsPage(.capture) }
        } else if store.history.clips.isEmpty && store.paused {
            EmptyShelf(symbol: "pause.circle", title: "Capture is paused", detail: "New copies will appear here when you resume.", button: "Resume Capture") { store.paused = false }
        } else if interactive && !store.query.isEmpty {
            let count = store.elsewhereCount
            if count > 0 {
                EmptyShelf(symbol: "magnifyingglass", title: "No matches on this pinboard", detail: "\(count) \(count == 1 ? "match" : "matches") in History.", button: "Search All History") { store.boardID = nil }
            } else {
                let hint = store.preferences.semanticSearch
                    ? "Try fewer words, app:Safari or type:image. Private clips are excluded."
                    : "Try fewer words, app:Safari, type:image or type:private."
                EmptyShelf(symbol: "magnifyingglass", title: "No matches", detail: hint, button: "Clear Search") { store.query = "" }
            }
        } else if let board {
            let hasClips = !store.history.clips.isEmpty
            EmptyShelf(symbol: "pin", title: "This pinboard is empty",
                       detail: hasClips ? "Choose clips below or drag a clip onto \(board.name) in the shelf." : "Copy something to add it to History, then pin it here.",
                       button: interactive && hasClips ? "Add Clips from History…" : nil) { addingToBoard = board }
        } else if store.hasCaptured {
            EmptyShelf(symbol: "doc.on.clipboard", title: "History is empty", detail: "Your next copy will appear here.", button: "Capture Settings…") { showSettingsPage(.capture) }
        } else {
            EmptyShelf(symbol: "doc.on.clipboard", title: "Your clipboard history", detail: "Copy text, a link, an image or a file. Press \(store.preferences.shelfShortcut.label) to find it here. Private clips stay hidden until you reveal them.", button: "Capture Settings…") { showSettingsPage(.capture) }
        }
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GlassInk.readable)
                .accessibilityHidden(true)
            ShelfSearchField(query: $store.query, focusRequest: store.searchFocusRequest, allowsKeyFocus: interactive, compact: compact) {
                if let clip = selectedClip { use(clip) }
            }
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(GlassInk.readable)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 136, idealWidth: compact ? 330 : 210, maxWidth: compact ? .infinity : 222)
        .frame(height: 30)
        .background(Capsule().fill(Color.primary.opacity(store.query.isEmpty ? 0.06 : 0.09)))
        .reportFrame("search")
    }

    private var newBoardForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Pinboard").font(.headline)
            TextField("Board name", text: $boardName).onSubmit(createBoard)
            HStack {
                Spacer()
                Button("Cancel") { creatingBoard = false }
                Button("Create", action: createBoard)
                    .disabled(!store.canCreateBoard(named: newName))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 254)
    }

    private func listWidth(in total: CGFloat) -> CGFloat {
        min(Metrics.listWidth, max(200, (total - 36) * 0.4))
    }

    private func historyList(_ clips: [Clip], selected: UUID) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(clips) { clip in
                        historyRow(clip, selected: selected)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .onChange(of: selected) { _, id in scroll.scrollTo(id) }
            .onChange(of: store.openCount) { _, _ in scroll.scrollTo(selected, anchor: .top) }
        }
    }

    private func historyRow(_ clip: Clip, selected: UUID) -> some View {
        let row = ClipRowView(
            clip: clip,
            selected: clip.id == selected,
            hovered: hoveredID == clip.id,
            pressed: pressedID == clip.id,
            search: interactive ? ClipQuery(store.query) : ClipQuery(""),
            repeated: store.repeatedTitles.contains(clip.listTitle),
            stackIndex: interactive ? store.stackPosition(for: clip) : nil
        )
        return row.modifier(RowInteractions(
            clipID: clip.id,
            interactive: interactive,
            hoveredID: $hoveredID,
            pressedID: $pressedID,
            onOpen: { use(clip) },
            onSelect: { store.selection = clip.id }
        ))
        .reportFrame("row.\(clip.id.uuidString)")
        .draggable(ClipReference(id: clip.id)) {
            Label("Pin Clip", systemImage: clip.isPrivate ? "lock.fill" : "pin")
                .padding(10).background(.regularMaterial, in: Capsule())
        }
        .overlay {
            if interactive {
                ActionMenuAnchor(presented: .constant(false), isRow: true) { actions(clip) }
            }
        }
        .accessibilityAction { use(clip) }
        .accessibilityAction(.showMenu) { store.selection = clip.id; store.actionMenuOpen = true }
        .accessibilityAction(named: Text(insertionTitle)) { use(clip) }
        .accessibilityAction(named: "Copy Only") { copy(clip) }
        .accessibilityAction(named: "Preview") { store.togglePreview(for: clip) }
        .accessibilityAction(named: "Favorite") { store.toggle(clip, on: .favorites) }
        .accessibilityAction(named: "Add to Paste Stack") { store.enqueueInStack(clip) }
        .accessibilityAction(named: "Rename") { beginRename(clip) }
        .accessibilityAction(named: "Actions") { store.selection = clip.id; store.actionMenuOpen = true }
        .accessibilityAction(named: "Delete Everywhere") { store.delete(clip) }
        .id(clip.id)
    }

    private func actions(_ clip: Clip) -> [ClipAction] {
        var items: [ClipAction] = []
        if canInsert {
            items.append(ClipAction(title: insertionTitle, symbol: "doc.on.clipboard", key: "\r", modifiers: []) { use(clip) })
        }
        items.append(ClipAction(title: "Copy Clip", symbol: "doc.on.doc", key: "c") { copy(clip) })
        items.append(contentsOf: ClipActionBuilder.transformActions(
            for: clip,
            canInsert: canInsert,
            available: store.menuTransforms(for: clip),
            transform: { kind in
                if kind == .plainText {
                    plainText(clip)
                } else {
                    transform(clip, kind)
                }
            },
            openItem: { openItem(clip) }
        ))
        items.append(ClipAction(title: "Add to Paste Stack", symbol: "text.badge.plus", key: "s") {
            store.enqueueInStack(clip)
        })
        let previewTitle = store.expanded ? "Collapse Preview" : "Preview"
        items.append(ClipAction(title: previewTitle, symbol: "sidebar.right", key: " ", modifiers: [], group: true) { store.togglePreview(for: clip) })
        items.append(ClipAction(title: "Rename Clip…", symbol: "pencil") { beginRename(clip) })
        if clip.isPrivate {
            let visible = store.revealed?.storageID == clip.storageID
            items.append(ClipAction(title: visible ? "Hide" : "Reveal Temporarily", symbol: visible ? "eye.slash" : "eye") {
                store.selection = clip.id
                if compact { store.expanded = true }
                Task { await store.toggleReveal(clip) }
            })
            items.append(ClipAction(title: "Remove Protection…", symbol: "lock.open") {
                clipToUnprotect = clip
            })
            items.append(ClipAction(title: "Lock Private Clips", symbol: "lock.fill") { store.lockPrivateClips() })
        } else {
            items.append(ClipAction(title: "Make Private", symbol: "lock") { store.protect(clip) })
        }
        let favorite = clip.boards.contains(Board.favorites.id)
        items.append(ClipAction(title: favorite ? "Remove from Favorites" : "Add to Favorites", symbol: favorite ? "star.slash" : "star", key: "d", group: true) {
            store.toggle(clip, on: .favorites)
        })
        let pinboards = store.history.boards.map { target in
            ClipAction(title: target.name, symbol: clip.boards.contains(target.id) ? "checkmark" : "pin") {
                store.toggle(clip, on: target)
            }
        }
        items.append(ClipAction(title: "Pinboards", symbol: "pin", children: pinboards))
        if let board, board.id != Board.favorites.id {
            items.append(ClipAction(title: "Remove from \(board.name)", symbol: "pin.slash", key: "\u{8}", modifiers: []) { store.toggle(clip, on: board) })
        }
        items.append(ClipAction(title: "Delete Everywhere", symbol: "trash", key: board == nil ? "\u{8}" : "", modifiers: [], group: true) { store.delete(clip) })
        return items
    }

    private func beginRename(_ clip: Clip) {
        clipName = clip.customName ?? ""
        clipToRename = clip
    }

    private func rename(_ clip: Clip) {
        store.change { history in
            guard let index = history.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            history.clips[index].rename(to: clipName)
        }
        clipToRename = nil
    }

    private func createBoard() {
        guard store.createBoard(named: newName) else { return }
        creatingBoard = false
        DispatchQueue.main.async {
            ShelfKeyboard.restoreAfterBoardCreation(in: NSApp.keyWindow)
        }
    }
}

enum ChipMetrics {
    static let selectedFill = 0.10
}

struct BoardChipBar: View {
    var boards: [Board]
    var selected: UUID?
    var onSelect: (UUID?) -> Void
    var onCreate: () -> Void
    var onRemove: (Board) -> Void
    var onAdd: ((Board) -> Void)?
    var onDrop: ((UUID, Board) -> Void)?

    var chips: some View {
        HStack(spacing: 2) {
            chip(title: "History", symbol: "clock", selected: selected == nil, frame: "chip.history") { onSelect(nil) }
                .id("chip-history")
            ForEach(boards) { board in
                chip(title: board.name, symbol: board.id == Board.favorites.id ? "star" : "pin", selected: selected == board.id, frame: "chip.\(board.id.uuidString)") {
                    onSelect(board.id)
                }
                .id(board.id.uuidString)
                .modifier(BoardDropTarget(board: board, add: onDrop))
                .contextMenu {
                    if let onAdd { Button("Add Clips from History…") { onAdd(board) } }
                    if board.id != Board.favorites.id {
                        Button("Remove Pinboard") { onRemove(board) }
                    }
                }
            }
            Button(action: onCreate) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GlassInk.readable)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Pinboard")
            .id("chip-new")
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                chips
                    .fixedSize(horizontal: true, vertical: false)
            }
            .scrollIndicators(.hidden)
            .frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: selected) { _, id in
                proxy.scrollTo(id?.uuidString ?? "chip-history", anchor: .center)
            }
        }
    }

    private func chip(title: String, symbol: String, selected: Bool, frame: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Metrics.chipSpacing) {
                Image(systemName: selected && symbol != "clock" ? symbol + ".fill" : symbol)
                    .font(.system(size: 12, weight: .medium))
                    .reportFrame(frame + ".icon")
                Text(ShelfLabel.display(title))
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .reportFrame(frame + ".label")
            }
            .foregroundStyle(selected ? AnyShapeStyle(Color.primary) : AnyShapeStyle(GlassInk.readable))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background { if selected { Capsule().fill(Color.primary.opacity(ChipMetrics.selectedFill)) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ShelfLabel.display(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .reportFrame(frame)
    }
}

private struct BoardDropTarget: ViewModifier {
    var board: Board
    var add: ((UUID, Board) -> Void)?
    @State private var targeted = false

    func body(content: Content) -> some View {
        if let add {
            content
                .background { if targeted { Capsule().fill(Color.accentColor.opacity(0.22)) } }
                .dropDestination(for: ClipReference.self) { references, _ in
                    for reference in references { add(reference.id, board) }
                    return !references.isEmpty
                } isTargeted: { targeted = $0 }
        } else { content }
    }
}

private struct RowInteractions: ViewModifier {
    var clipID: UUID
    var interactive: Bool
    @Binding var hoveredID: UUID?
    @Binding var pressedID: UUID?
    var onOpen: () -> Void
    var onSelect: () -> Void

    func body(content: Content) -> some View {
        content
            .onTapGesture(count: 2) {
                guard interactive else { return }
                onOpen()
            }
            .onTapGesture {
                guard interactive else { return }
                NSApp.keyWindow?.makeFirstResponder(nil)
                onSelect()
            }
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    hoveredID = clipID
                case .ended:
                    if hoveredID == clipID { hoveredID = nil }
                    if pressedID == clipID { pressedID = nil }
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
                pressedID = clipID
            }.onEnded { _ in
                if pressedID == clipID { pressedID = nil }
            })
    }
}

struct HeaderIcon: View {
    var symbol: String
    var tint: Color?
    var label: String
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint ?? GlassInk.color(scheme))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
