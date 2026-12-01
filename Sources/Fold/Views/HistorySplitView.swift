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
    var dismiss: () -> Void = {}
    var openSettings: () -> Void = {}
    var canPaste: () -> Bool = { false }
    var interactive = true
    var usesBoardOverride = false
    var boardOverride: UUID? = nil
    var showsCardFill = true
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
    @State private var clipName = ""
    @State private var boardPendingRemoval: Board?

    private var activeBoardID: UUID? { usesBoardOverride ? boardOverride : store.boardID }
    private var displayed: [Clip] { store.clips(matching: activeBoardID, query: store.query) }
    private var selectedClip: Clip? { displayed.first { $0.id == store.selection } ?? displayed.first }
    private var onBoard: Bool { activeBoardID != nil }
    private var newName: String { boardName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 14)
                    .frame(height: Metrics.headerHeight)
                if let selectedClip {
                    HStack(spacing: 12) {
                        historyList(displayed, selected: selectedClip.id)
                            .frame(width: listWidth(in: geo.size.width))
                        ClipCard(
                            clip: selectedClip,
                            query: store.query,
                            canPaste: canPaste(),
                            drawsFill: showsCardFill,
                            load: { store.previewPayload(selectedClip) },
                            paste: { use(selectedClip) },
                            copy: { copy(selectedClip) },
                            favorite: { store.toggle(selectedClip, on: .favorites) },
                            delete: { store.delete(selectedClip) }
                        )
                        .id(selectedClip.storageID)
                    }
                    .padding([.horizontal, .bottom], 12)
                    .popover(isPresented: Binding(get: { interactive && store.previewID == selectedClip.id }, set: { shown in
                        if !shown { store.previewID = nil }
                    })) {
                        ClipCard(
                            clip: selectedClip,
                            query: store.query,
                            canPaste: canPaste(),
                            load: { store.previewPayload(selectedClip) },
                            paste: { use(selectedClip) },
                            copy: { copy(selectedClip) },
                            favorite: { store.toggle(selectedClip, on: .favorites) },
                            delete: { store.delete(selectedClip) }
                        )
                        .frame(width: 530, height: 390)
                        .onExitCommand { store.previewID = nil }
                    }
                } else {
                    EmptyShelf(searching: !store.query.isEmpty, board: onBoard, paused: store.paused)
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
        .onPreferenceChange(FramePreference.self) { frameStore?.merge($0) }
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
        .panelGlass()
        .mask(RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous))
        .background { if interactive { PanelCorners() } }
        .background {
            PanelIdentityMarker()
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier(PanelChrome.identifier)
        .onChange(of: store.boardID) { _, _ in
            clearHover()
            guard interactive else { return }
            store.query = ""
            store.selection = nil
            store.previewID = nil
        }
        .onChange(of: store.query) { _, _ in
            clearHover()
            guard interactive else { return }
            store.selection = nil
        }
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
        .sheet(item: $clipToRename) { clip in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Clip").font(.headline)
                TextField("Clip name", text: $clipName)
                HStack {
                    Spacer()
                    Button("Cancel") { clipToRename = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") { rename(clip) }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 320)
        }
        .alert("Remove this pinboard?", isPresented: removalPresented) {
            Button("Cancel", role: .cancel) { boardPendingRemoval = nil }
            Button("Remove pinboard", role: .destructive) {
                if let board = boardPendingRemoval { store.removeBoard(board.id) }
                boardPendingRemoval = nil
            }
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

    private var header: some View {
        HStack(spacing: Metrics.labelGap) {
            BoardChipBar(
                boards: store.history.boards,
                selected: activeBoardID,
                onSelect: { board in
                    guard interactive else { return }
                    store.boardID = board
                },
                onCreate: {
                    guard interactive else { return }
                    boardName = ""
                    creatingBoard = true
                },
                onRemove: { board in
                    guard interactive, board.id != Board.favorites.id else { return }
                    boardPendingRemoval = board
                }
            )
            if let notice = store.notice {
                Text(ShelfLabel.display(notice))
                    .font(.system(size: 12))
                    .foregroundStyle(GlassInk.readable)
                    .lineLimit(1)
                    .frame(maxWidth: 180)
            } else if store.captureDenied || !store.shortcutAvailable {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(AttentionInk())
                    .accessibilityLabel(store.captureDenied ? "Clipboard access denied" : "Shortcut unavailable")
            }
            search
                .reportFrame("search")
            ClearLabeledButton {
                guard interactive else { return }
                store.clearUnpinned()
            }
            HeaderIcon(symbol: store.paused ? "play.fill" : "pause.fill", tint: store.paused ? StatusInk.attention(scheme) : nil, label: store.paused ? "Resume Capture" : "Pause Capture") {
                guard interactive else { return }
                store.paused.toggle()
            }
            .reportFrame("pause")
            HeaderIcon(symbol: "gearshape", tint: nil, label: "Settings") {
                guard interactive else { return }
                openSettings()
            }
        }
        .popover(isPresented: $creatingBoard, arrowEdge: .bottom) { newBoardForm }
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GlassInk.readable)
                .accessibilityHidden(true)
            ShelfSearchField(query: $store.query, focusRequest: store.searchFocusRequest, allowsKeyFocus: interactive) {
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
        .frame(minWidth: 140, idealWidth: 220, maxWidth: 220)
        .frame(height: 30)
        .background(Capsule().fill(Color.primary.opacity(store.query.isEmpty ? 0.06 : 0.09)))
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
            pressed: pressedID == clip.id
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
        .contextMenu { clipActions(clip) }
        .accessibilityAction(named: "Paste") { use(clip) }
        .accessibilityAction(named: "Copy") { copy(clip) }
        .accessibilityAction(named: "Preview") { store.selection = clip.id; store.previewID = clip.id }
        .accessibilityAction(named: "Favorite") { store.toggle(clip, on: .favorites) }
        .accessibilityAction(named: "Rename") { beginRename(clip) }
        .accessibilityAction(named: "Delete") { store.delete(clip) }
        .id(clip.id)
    }

    @ViewBuilder private func clipActions(_ clip: Clip) -> some View {
        Button("Preview") { store.selection = clip.id; store.previewID = clip.id }
        Button("Copy Clip") { copy(clip) }
        Button("Rename Clip…") { beginRename(clip) }
        if canPaste() { Button("Paste into Previous App") { use(clip) } }
        Menu("Pinboards") {
            ForEach(store.history.boards) { board in
                Button { store.toggle(clip, on: board) } label: {
                    if clip.boards.contains(board.id) {
                        Label(board.name, systemImage: "checkmark")
                    } else {
                        Text(board.name)
                    }
                }
            }
        }
        Divider()
        Button("Delete Clip", role: .destructive) { store.delete(clip) }
    }

    private func beginRename(_ clip: Clip) {
        clipName = clip.listTitle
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
    @Environment(\.colorScheme) private var scheme

    var chips: some View {
        HStack(spacing: 2) {
            chip(title: "History", symbol: "clock", selected: selected == nil, frame: "chip.history") { onSelect(nil) }
                .id("chip-history")
            ForEach(boards) { board in
                chip(title: board.name, symbol: board.id == Board.favorites.id ? "star" : "pin", selected: selected == board.id, frame: "chip.\(board.id.uuidString)") {
                    onSelect(board.id)
                }
                .id(board.id.uuidString)
                .contextMenu {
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
            .foregroundStyle(selected ? Color.primary : GlassInk.color(scheme))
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
