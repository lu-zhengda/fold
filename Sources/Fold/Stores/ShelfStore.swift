import SwiftUI
import AppKit

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var history = History()
    @Published var boardID: UUID?
    @Published var query = ""
    @Published var selection: UUID?
    @Published var notice: String?
    @Published var openCount = 0
    @Published var searchFocusRequest = 0
    @Published var previewID: UUID?
    @Published var captureDenied = false
    @Published var shortcutAvailable = true
    @Published var paused = UserDefaults.standard.bool(forKey: "capturePaused") {
        didSet {
            lastChange = NSPasteboard.general.changeCount
            UserDefaults.standard.set(paused, forKey: "capturePaused")
        }
    }
    @Published var createBoardRequest = 0
    @Published var historyLimit = HistoryLimit.unlimited {
        didSet {
            guard historyLimit != oldValue else { return }
            guard !loadingHistoryLimit else { return }
            applyHistoryLimit(previous: oldValue)
        }
    }
    private var loadingHistoryLimit = false
    private var library: Library?
    /// Set only for `--library-folder`. Lets the smoke check capture even if
    /// the developer has paused capture, without writing that preference.
    private var smokeLibrary: URL?
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var noticeID = UUID()

    init() {}

    init(library: Library) {
        self.library = library
        history = library.history
        loadHistoryLimit(from: library.history.unpinnedLimit)
    }

    var visible: [Clip] { clips(matching: boardID, query: query) }

    func clips(matching board: UUID?, query rawQuery: String) -> [Clip] {
        let term = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return history.clips.filter { clip in
            (board.map { clip.boards.contains($0) } ?? true) && clip.matches(term)
        }
    }
    var selected: Clip? { visible.first { $0.id == selection } ?? visible.first }

    func start() {
        do {
            let arguments = CommandLine.arguments
            let folder: URL
            if let override = LibraryLocation.overrideFolder(arguments: arguments) {
                smokeLibrary = override
                folder = override
            } else {
                let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                folder = LibraryLocation.folder(arguments: arguments, applicationSupport: root)
            }
            let opened = try Library(folder: folder)
            library = opened
            history = opened.history
            loadHistoryLimit(from: opened.history.unpinnedLimit)
        } catch { notice = "Couldn’t open local history. \(error.localizedDescription)"; return }
        let timer = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.capture() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func capture() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        captureDenied = board.accessBehavior == .alwaysDeny
        if captureDenied {
            noteCapture("denied")
            return
        }
        guard smokeLibrary != nil || !paused, let library else { return }
        guard let payload = Clipboard.read(board) else {
            noteCapture("unreadable")
            return
        }
        do {
            let app = NSWorkspace.shared.frontmostApplication
            try library.record(payload, source: app?.localizedName ?? "Clipboard", sourceBundleID: app?.bundleIdentifier)
            history = library.history
            noteCapture("recorded")
        } catch {
            noteCapture("save-failed")
            message("Couldn’t save this clip. \(error.localizedDescription)")
        }
    }

    /// Writes a one-line capture result next to the temporary history index.
    /// No-op unless `--library-folder` was passed.
    private func noteCapture(_ status: String) {
        guard let smokeLibrary else { return }
        let behavior: String
        switch NSPasteboard.general.accessBehavior {
        case .default: behavior = "default"
        case .ask: behavior = "ask"
        case .alwaysAllow: behavior = "alwaysAllow"
        case .alwaysDeny: behavior = "alwaysDeny"
        @unknown default: behavior = "unknown"
        }
        let line = status + " " + behavior + "\n"
        try? Data(line.utf8).write(to: smokeLibrary.appendingPathComponent("capture-status.txt"), options: .atomic)
    }

    func previewPayload(_ clip: Clip) -> Payload? {
        try? library?.payload(for: clip.id)
    }

    func restore(_ clip: Clip, authorizeFile: (URL) -> URL?) -> Bool {
        guard let library else { return false }
        do {
            var payload = try library.payload(for: clip.id)
            if clip.kind == .files {
                let bookmarks = payload.fileBookmarks
                try FileClips.restore(&payload, to: .general, authorize: authorizeFile)
                if payload.fileBookmarks != bookmarks { try library.savePayload(payload, for: clip.id) }
            } else if !Clipboard.write(payload, to: .general) {
                message("Couldn’t copy this clip.")
                return false
            }
            lastChange = NSPasteboard.general.changeCount
            bumpToFront(clip)
            return true
        } catch CocoaError.userCancelled {
            return false
        } catch {
            message("Couldn’t restore this clip. \(error.localizedDescription)")
            return false
        }
    }

    func change(_ edit: (inout History) -> Void) {
        guard let library else { return }
        do {
            try library.update(edit)
            history = library.history
        } catch { message("Couldn’t save changes. \(error.localizedDescription)") }
    }

    func canCreateBoard(named name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !history.boards.contains { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    @discardableResult
    func createBoard(named name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canCreateBoard(named: trimmed) else { return false }
        let board = Board(id: UUID(), name: trimmed)
        change { $0.boards.append(board) }
        guard history.boards.contains(where: { $0.id == board.id }) else { return false }
        boardID = board.id
        return true
    }

    func removeBoard(_ id: UUID) {
        guard id != Board.favorites.id else { return }
        change {
            $0.boards.removeAll { $0.id == id }
            let targets = $0.clips.filter { $0.boards.contains(id) }.map(\.id)
            var demotedIDs: [UUID] = []
            for clipID in targets {
                guard let index = $0.clips.firstIndex(where: { $0.id == clipID }) else { continue }
                $0.clips[index].boards.remove(id)
                if $0.clips[index].boards.isEmpty {
                    demotedIDs.append(clipID)
                }
            }
            demoteUnpinnedBlock(demotedIDs, in: &$0)
        }
        if boardID == id { boardID = nil }
    }

    func clearUnpinned() {
        change { $0.clips.removeAll { $0.boards.isEmpty } }
        lastChange = NSPasteboard.general.changeCount
    }

    private func applyHistoryLimit(previous: HistoryLimit) {
        guard let library else { return }
        let cap = historyLimit.maxUnpinned
        let previousCap = previous.maxUnpinned
        let lowered = Self.isStrictlyLowerCap(new: cap, than: previousCap)
        do {
            try library.update { state in
                state.unpinnedLimit = cap
                if lowered {
                    Library.trimByCount(&state, maxUnpinned: cap)
                }
            }
            history = library.history
            HistoryLimit.stored = historyLimit
        } catch { message("Couldn’t save changes. \(error.localizedDescription)") }
    }

    private static func isStrictlyLowerCap(new: Int?, than old: Int?) -> Bool {
        capRank(new) < capRank(old)
    }

    private static func capRank(_ cap: Int?) -> Int {
        cap ?? .max
    }

    private func loadHistoryLimit(from cap: Int?) {
        loadingHistoryLimit = true
        historyLimit = HistoryLimit.from(persistedCap: cap)
        loadingHistoryLimit = false
    }

    private func bumpToFront(_ clip: Clip) {
        change {
            guard let index = $0.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            var item = $0.clips.remove(at: index)
            item.date = .now
            $0.clips.insert(item, at: 0)
        }
    }

    private func demoteToFront(at index: Int, in history: inout History) {
        var item = history.clips.remove(at: index)
        item.date = .now
        history.clips.insert(item, at: 0)
    }

    private func demoteUnpinnedBlock(_ clipIDs: [UUID], in history: inout History) {
        guard !clipIDs.isEmpty else { return }
        var block: [Clip] = []
        for id in clipIDs {
            guard let index = history.clips.firstIndex(where: { $0.id == id }) else { continue }
            block.append(history.clips.remove(at: index))
        }
        let anchor = Date.now
        for index in block.indices {
            block[index].date = anchor.addingTimeInterval(-TimeInterval(index) * 0.001)
        }
        history.clips.insert(contentsOf: block, at: 0)
    }

    func selectBoard(number: Int) {
        guard (1...9).contains(number) else { return }
        if number == 1 {
            boardID = nil
            return
        }
        let index = number - 2
        guard history.boards.indices.contains(index) else { return }
        boardID = history.boards[index].id
    }

    func requestNewBoard() { createBoardRequest += 1 }

    func toggle(_ clip: Clip, on board: Board) {
        change {
            guard let index = $0.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            if $0.clips[index].boards.contains(board.id) {
                $0.clips[index].boards.remove(board.id)
                if $0.clips[index].boards.isEmpty {
                    demoteToFront(at: index, in: &$0)
                }
            } else {
                $0.clips[index].boards.insert(board.id)
            }
        }
    }

    func move(_ delta: Int) {
        let cards = visible
        guard !cards.isEmpty else { return }
        let index = cards.firstIndex { $0.id == selection } ?? 0
        selection = cards[min(max(0, index + delta), cards.count - 1)].id
    }

    func delete(_ clip: Clip) {
        let cards = visible
        let wasSelected = selected?.id == clip.id
        change { $0.clips.removeAll { $0.id == clip.id } }
        guard wasSelected, !history.clips.contains(where: { $0.id == clip.id }),
              let index = cards.firstIndex(where: { $0.id == clip.id }) else { return }
        let remaining = visible
        selection = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
    }

    func message(_ text: String) {
        let id = UUID()
        noticeID = id
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard self?.noticeID == id else { return }
            self?.notice = nil
        }
    }
}
