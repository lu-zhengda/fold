import SwiftUI
import AppKit

struct RevealedClip {
    let storageID: UUID
    let payload: Payload
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var history = History() {
        didSet {
            if !history.clips.isEmpty && !hasCaptured && smokeLibrary == nil {
                hasCaptured = true
                defaults.set(true, forKey: "hasCaptured")
            }
            if let cached = transformCache, !history.clips.contains(where: { $0.storageID == cached.storageID && !$0.isPrivate }) {
                transformCache = nil
            }
            /// A transform can have an owner even when Paste Previous cannot replay it.
            if let owner = expiry.sourceID, !history.clips.contains(where: { $0.id == owner }) {
                expiry.clear()
            }
            searchIndex.update(history.clips, publicOnly: preferences.semanticSearch)
            if preferences.semanticSearch { rebuildSemantics() }
            pruneStack()
            unpinnedCount = HistoryStats.unpinnedCount(history)
            refreshResults()
        }
    }
    @Published var boardID: UUID? { didSet { if oldValue != boardID { resetResults() } } }
    @Published var query = "" { didSet { if oldValue != query { updateSemanticQuery(); resetResults() } } }
    @Published var selection: UUID? {
        didSet {
            guard oldValue != selection else { return }
            if previewID != nil && previewID != selection { previewID = nil }
            conceal()
        }
    }
    @Published var notice: String?
    @Published var openCount = 0
    @Published var searchFocusRequest = 0
    @Published var previewID: UUID? { didSet { if oldValue != previewID { conceal() } } }
    @Published var expanded = false { didSet { if oldValue != expanded { conceal() } } }
    @Published var destinationName: String?
    @Published var captureDenied = false
    @Published var shortcutAvailable = true
    @Published var previousShortcutAvailable = true
    @Published var stackShortcutAvailable = true
    @Published var recordingShortcut = false
    @Published var actionMenuOpen = false
    @Published private(set) var pasteStack = PasteStack() {
        didSet {
            if !pasteStack.isRecording { pendingCopy?.enqueueInStack = false }
            resolveStack()
        }
    }
    /// Queued clips in paste order. Resolved when the stack or history changes, so drawing the panel never scans history.
    private(set) var stackEntries: [ResolvedStackEntry] = []
    /// Shown in the Paste Stack panel until the next paste, recording or close.
    @Published private(set) var stackNotice: String?
    private var removingByHand = false
    @Published private(set) var startupError: String?
    @Published private(set) var revealed: RevealedClip?
    @Published private(set) var authenticating = false
    @Published private(set) var undoItem: DeletedClip?
    @Published var preferences: ShelfPreferences {
        didSet {
            guard preferences != oldValue else { return }
            if smokeLibrary == nil {
                if !preferences.includePrivate { pendingCopy?.includePrivate = false }
                if let source = pendingCopy?.bundleID, preferences.excludedApps[source] != nil { pendingCopy?.skipCapture = true }
            }
            preferences.save(to: defaults)
            if preferences.sessionSeconds != oldValue.sessionSeconds { lockPrivateClips() }
            if preferences.retentionDays != oldValue.retentionDays { pruneByAge() }
            if preferences.recognizeText != oldValue.recognizeText { updateRecognition() }
            if preferences.semanticSearch != oldValue.semanticSearch {
                searchIndex.update(history.clips, publicOnly: preferences.semanticSearch)
                rebuildSemantics()
                updateSemanticQuery()
                resetResults()
            } else if preferences.semanticSearch && preferences.recognizeText != oldValue.recognizeText {
                rebuildSemantics()
                refreshResults()
            }
            if preferences.compact != oldValue.compact { previewID = nil; expanded = false; conceal() }
            if preferences.stackOrder != oldValue.stackOrder { pasteStack.order = preferences.stackOrder }
        }
    }
    @Published private(set) var resumeDate: Date?
    @Published var paused: Bool {
        didSet {
            let revision = pasteboard.changeCount
            if revision != lastChange {
                pendingCopy = pasteboard.types?.isEmpty == true
                    ? PendingCopy(sourceName: "Clipboard", bundleID: nil, prior: nil, deadline: .now.advanced(by: .milliseconds(100)),
                                  skipCapture: true, includePrivate: false, enqueueInStack: false)
                    : nil
            }
            lastChange = revision
            currentClipID = nil
            pendingCopy?.skipCapture = true
            if paused && pasteStack.isRecording { pasteStack.isRecording = false }
            defaults.set(paused, forKey: "capturePaused")
            if !paused { resumeDate = nil; defaults.removeObject(forKey: "resumeDate") }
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
    private(set) var hasCaptured: Bool
    private var library: Library?
    /// Set only for `--library-folder`. Lets the smoke check capture even if
    /// the developer has paused capture, without writing that preference.
    private var smokeLibrary: URL?
    private let pasteboard: NSPasteboard
    private let defaults: UserDefaults
    private let session: PrivateSession
    private let expiry: ClipboardExpiry
    private var revealTask: Task<Void, Never>?
    private(set) var recognitionTask: Task<Void, Never>?
    private var authenticationID: UUID?
    private var currentClipID: UUID?
    private var previousClipID: UUID?
    private var nextPrune = Date.distantPast
    private var undoTask: Task<Void, Never>?
    private(set) var lastChange: Int
    private struct PendingCopy {
        let sourceName: String
        let bundleID: String?
        let prior: UUID?
        let deadline: ContinuousClock.Instant
        var skipCapture = false
        var includePrivate: Bool
        var enqueueInStack: Bool
    }
    private var pendingCopy: PendingCopy?
    private var nextMaintenance = ContinuousClock.now
    private var timer: Timer?
    private var noticeID = UUID()

    init(pasteboard: NSPasteboard = .general, defaults: UserDefaults = .standard, session: PrivateSession? = nil) {
        self.defaults = defaults
        self.session = session ?? PrivateSession(authenticator: MacAuthenticator())
        expiry = ClipboardExpiry(board: pasteboard)
        self.pasteboard = pasteboard
        lastChange = pasteboard.changeCount
        preferences = ShelfPreferences.load(from: defaults)
        hasCaptured = defaults.bool(forKey: "hasCaptured")
        paused = defaults.bool(forKey: "capturePaused")
        resumeDate = defaults.object(forKey: "resumeDate") as? Date
        pasteStack.order = preferences.stackOrder
    }

    convenience init(library: Library, pasteboard: NSPasteboard = .general, defaults: UserDefaults = .standard, session: PrivateSession? = nil) {
        self.init(pasteboard: pasteboard, defaults: defaults, session: session)
        self.library = library
        history = library.history
        loadHistoryLimit(from: library.history.unpinnedLimit)
    }

    private(set) var visible: [Clip] = []
    private var searchIndex = ClipSearchIndex()
    var repeatedTitles: Set<String> { searchIndex.repeatedTitles }
    private(set) var elsewhereCount = 0
    private(set) var unpinnedCount = 0
    var canClearFromShelf: Bool { boardID == nil && query.isEmpty && unpinnedCount > 0 }
    var selected: Clip? { visible.first { $0.id == selection } ?? visible.first }
    var currentRevision: Int { pasteboard.changeCount }
    var isCompact: Bool { preferences.compact && !expanded }
    /// A writer has cleared the pasteboard but not filled it yet.
    var copyPending: Bool { pendingCopy != nil }

    var previousClip: Clip? {
        guard !paused, lastChange == pasteboard.changeCount, let currentClipID, let previousClipID,
              history.clips.contains(where: { $0.id == currentClipID }) else { return nil }
        return history.clips.first { $0.id == previousClipID }
    }

    func togglePreview(for clip: Clip) {
        selection = clip.id
        if preferences.compact {
            expanded.toggle()
        } else {
            previewID = previewID == clip.id ? nil : clip.id
        }
    }

    func closeShelf() {
        if authenticating { lockPrivateClips() }
        conceal()
        previewID = nil
        actionMenuOpen = false
        expanded = false
        if !query.isEmpty { query = "" }
    }

    private func remember(_ id: UUID, after prior: UUID?) {
        if prior != id { previousClipID = prior }
        currentClipID = id
    }

    private func resetResults() {
        selection = nil
        previewID = nil
        conceal()
        refreshResults()
    }

    private func refreshResults() {
        visible = clips(matching: boardID, query: query)
        elsewhereCount = boardID != nil && visible.isEmpty && !query.isEmpty ? clips(matching: nil, query: query).count : 0
        if let previewID, selected?.id != previewID { self.previewID = nil }
        if visible.isEmpty && actionMenuOpen { actionMenuOpen = false }
        if let revealed, selected?.storageID != revealed.storageID { conceal() }
    }

    func clips(matching board: UUID?, query rawQuery: String) -> [Clip] {
        var scores: [UUID: Double]?
        if preferences.semanticSearch {
            scores = rawQuery == query ? queryVector.map { semantics.scores(for: $0) } ?? [:] : [:]
        }
        return ClipQuery(rawQuery).results(in: history.clips, board: board, index: searchIndex, scores: scores)
    }

    private var encoder: SentenceEncoder?
    private var semantics = SemanticIndex()
    private var encodedQuery: String?
    private var queryVector: [Double]?
    private(set) var indexingTask: Task<Void, Never>?
    private(set) var queryTask: Task<Void, Never>?
    @Published private(set) var semanticUnavailable = false

    func topic(for clip: Clip) -> String? {
        guard !clip.isPrivate, let entry = semantics.entries[clip.id], entry.storageID == clip.storageID else { return nil }
        return entry.topic
    }

    private func updateSemanticQuery() {
        let text = preferences.semanticSearch && !semanticUnavailable ? ClipQuery(query).semanticText : nil
        guard text != encodedQuery else { return }
        encodedQuery = text
        queryTask?.cancel()
        queryTask = nil
        queryVector = nil
        guard let encoder, let text else { return }
        queryTask = Task { [weak self] in
            guard let vector = await encoder.vector(text), !Task.isCancelled, let self else { return }
            queryVector = vector
            objectWillChange.send()
            refreshResults()
        }
    }

    private func rebuildSemantics() {
        indexingTask?.cancel()
        indexingTask = nil
        guard preferences.semanticSearch else {
            encoder = nil
            semantics = SemanticIndex()
            semanticUnavailable = false
            return
        }
        guard !semanticUnavailable else { return }
        let encoder = self.encoder ?? SentenceEncoder()
        self.encoder = encoder
        let ocr = preferences.recognizeText
        let pending = semantics.reconcile(history.clips, ocr: ocr)
        guard !pending.isEmpty || semantics.topics.isEmpty else { return }
        indexingTask = Task(priority: .utility) { [weak self] in
            let available = await encoder.available
            guard !Task.isCancelled else { return }
            guard available else {
                self?.semanticUnavailable = true
                self?.updateSemanticQuery()
                return
            }
            if self?.semantics.topics.isEmpty == true {
                let topics = await encoder.topics()
                guard !Task.isCancelled else { return }
                self?.semantics.topics = topics
            }
            for (offset, index) in pending.enumerated() {
                guard !Task.isCancelled, let self, history.clips.indices.contains(index) else { return }
                let clip = history.clips[index]
                guard let text = SemanticIndex.input(clip, ocr: ocr) else { continue }
                let vector = await encoder.vector(text)
                guard !Task.isCancelled else { return }
                semantics.insert(clip, ocr: ocr, vector: vector)
                if offset % 32 == 0 { publishSemantics() }
            }
            if !Task.isCancelled { self?.publishSemantics() }
        }
    }

    private func publishSemantics() {
        objectWillChange.send()
        if queryVector != nil { refreshResults() }
    }

    func start() {
        guard timer == nil else { return }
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
            let opened = try LibraryLocation.open(folder: folder, smoke: smokeLibrary != nil)
            library = opened
            history = opened.history
            loadHistoryLimit(from: opened.history.unpinnedLimit)
            startupError = nil
            captureDenied = pasteboard.accessBehavior == .alwaysDeny
            if smokeLibrary == nil { pruneByAge(); updateRecognition() }
        } catch {
            startupError = error.localizedDescription
            return
        }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.015
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Keep the fast idle path to a revision check. Refresh permission, pause and retention on a slower cadence.
    func poll(now: ContinuousClock.Instant = .now) {
        guard pendingCopy != nil || pasteboard.changeCount != lastChange || nextMaintenance <= now else { return }
        nextMaintenance = now.advanced(by: .milliseconds(500))
        capture(now: now)
    }

    func capture(source: NSRunningApplication? = NSWorkspace.shared.frontmostApplication, now: ContinuousClock.Instant = .now) {
        capture(sourceName: source?.localizedName ?? "Clipboard", bundleID: source?.bundleIdentifier, now: now)
    }

    func capture(sourceName: String, bundleID: String?, now: ContinuousClock.Instant = .now) {
        if smokeLibrary == nil, let resumeDate, resumeDate <= .now { paused = false }
        if nextPrune <= .now && smokeLibrary == nil { pruneByAge() }
        let board = pasteboard
        let denied = board.accessBehavior == .alwaysDeny
        if captureDenied != denied { captureDenied = denied }
        let revision = board.changeCount
        let retry = revision == lastChange ? pendingCopy : nil
        guard revision != lastChange || retry != nil else { return }
        /// An unseen revision could have replaced the last known clip, even if this copy is a duplicate.
        let prior = revision == (lastChange &+ 1) ? currentClipID : nil
        lastChange = revision
        currentClipID = nil
        pendingCopy = nil
        if captureDenied {
            noteCapture("denied")
            return
        }
        guard let library else { return }
        let sources = [bundleID, retry?.bundleID].compactMap { $0 }
        let ignored = smokeLibrary == nil && (paused || sources.contains { preferences.excludedApps[$0] != nil })
        /// Paste Previous can open the shelf and sample twice before a writer finishes the same revision.
        var copy = retry ?? PendingCopy(sourceName: sourceName, bundleID: bundleID, prior: prior,
                                        deadline: now.advanced(by: .milliseconds(100)),
                                        includePrivate: smokeLibrary != nil || preferences.includePrivate,
                                        enqueueInStack: smokeLibrary == nil && pasteStack.isRecording)
        if ignored { copy.skipCapture = true }
        if now < copy.deadline, board.types?.isEmpty == true {
            pendingCopy = copy
            return
        }
        guard !copy.skipCapture else { return }
        guard board.changeCount == revision, let payload = Clipboard.read(board, includePrivate: copy.includePrivate),
              board.changeCount == revision else {
            noteCapture("unreadable")
            return
        }
        do {
            guard let clip = try library.record(payload, source: copy.sourceName, sourceBundleID: copy.bundleID, includePrivate: copy.includePrivate) else { return }
            remember(clip.id, after: copy.prior)
            history = library.history
            if copy.enqueueInStack && smokeLibrary == nil { enqueueInStack(clip.id) }
            if clip.kind == .image, !clip.isPrivate { updateRecognition() }
            noteCapture("recorded")
        } catch {
            noteCapture("save-failed")
            message("Couldn’t save this clip. \(error.localizedDescription)")
        }
    }

    func pause(for interval: TimeInterval) {
        paused = true
        resumeDate = Date().addingTimeInterval(interval)
        defaults.set(resumeDate, forKey: "resumeDate")
    }

    func pruneByAge(now: Date = Date()) {
        nextPrune = now.addingTimeInterval(60)
        guard preferences.retentionDays > 0 else { return }
        let cutoff = now.addingTimeInterval(-86_400 * Double(preferences.retentionDays))
        guard history.clips.contains(where: { $0.boards.isEmpty && $0.date < cutoff }) else { return }
        change { $0.clips.removeAll { $0.boards.isEmpty && $0.date < cutoff } }
    }

    private func updateRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        guard preferences.recognizeText else {
            undoItem?.clip.recognizedText = nil
            change { history in
                for index in history.clips.indices { history.clips[index].recognizedText = nil }
            }
            return
        }
        let pending = history.clips.filter { $0.kind == .image && !$0.isPrivate && $0.recognizedText == nil }
        guard !pending.isEmpty else { return }
        recognitionTask = Task(priority: .utility) { [weak self] in
            for clip in pending {
                guard !Task.isCancelled else { return }
                guard let bytes = self?.previewPayload(clip)?.imageData,
                      let text = try? await ImageText.recognize(in: bytes) else { continue }
                guard !Task.isCancelled else { return }
                self?.indexRecognizedText(text, for: clip.storageID)
            }
        }
    }

    func indexRecognizedText(_ text: String, for storageID: UUID) {
        guard preferences.recognizeText else { return }
        change { state in
            guard let index = state.clips.firstIndex(where: { $0.storageID == storageID }),
                  state.clips[index].kind == .image, !state.clips[index].isPrivate else { return }
            if let category = PrivateKind.classify(text) {
                state.clips[index].protect(as: category)
            } else {
                state.clips[index].recognizedText = String(text.prefix(32_768))
            }
        }
    }

    /// Writes a one-line capture result next to the temporary history index.
    /// No-op unless `--library-folder` was passed.
    private func noteCapture(_ status: String) {
        guard let smokeLibrary else { return }
        let behavior: String
        switch pasteboard.accessBehavior {
        case .default: behavior = "default"
        case .ask: behavior = "ask"
        case .alwaysAllow: behavior = "alwaysAllow"
        case .alwaysDeny: behavior = "alwaysDeny"
        @unknown default: behavior = "unknown"
        }
        let line = status + " " + behavior + "\n"
        try? Data(line.utf8).write(to: smokeLibrary.appendingPathComponent("capture-status.txt"), options: .atomic)
    }

    /// Cache only action identifiers for the last menu, never decrypted text.
    private(set) var transformCache: (storageID: UUID, actions: [ClipTransform])?

    func canDeliver(_ clip: Clip) -> Bool {
        history.clips.contains {
            $0.id == clip.id && $0.storageID == clip.storageID && $0.isPrivate == clip.isPrivate && $0.kind == clip.kind
        }
    }

    func menuTransforms(for clip: Clip) -> [ClipTransform] {
        guard !clip.isPrivate, canDeliver(clip), clip.kind != .files, clip.kind != .image,
              clip.size <= ClipTransform.maxDiscoveryBytes else { return [] }
        if let cached = transformCache, cached.storageID == clip.storageID { return cached.actions }
        guard let payload = previewPayload(clip), let text = Clipboard.plainText(payload) else { return [] }
        let actions = ClipTransform.available(for: clip.kind, text: text)
        transformCache = (clip.storageID, actions)
        return actions
    }

    func previewPayload(_ clip: Clip) -> Payload? {
        guard !clip.isPrivate, canDeliver(clip) else { return nil }
        return try? library?.payload(for: clip.id)
    }

    func authorize(_ clip: Clip, reason: String) async -> PrivateGrant? {
        guard clip.isPrivate, !authenticating,
              history.clips.contains(where: { $0.id == clip.id && $0.storageID == clip.storageID && $0.isPrivate }) else { return nil }
        let request = UUID()
        authenticationID = request
        authenticating = true
        let grant = await session.grant(for: clip, duration: TimeInterval(preferences.sessionSeconds), reason: reason)
        guard authenticationID == request else { return nil }
        authenticating = false
        authenticationID = nil
        guard let grant else {
            message("Private clip stayed locked.")
            return nil
        }
        guard history.clips.contains(where: { $0.id == clip.id && $0.storageID == clip.storageID && $0.isPrivate }) else { return nil }
        return grant
    }

    func toggleReveal(_ clip: Clip) async {
        if revealed?.storageID == clip.storageID { conceal(); return }
        guard selected?.id == clip.id,
              let grant = await authorize(clip, reason: "Reveal a private clip in Fold."),
              selected?.storageID == clip.storageID, let library else { return }
        do {
            let payload = try library.payload(for: clip.id, grant: grant)
            conceal()
            revealed = RevealedClip(storageID: clip.storageID, payload: payload)
            let duration = preferences.sessionSeconds > 0 ? min(session.remaining, 15) : 15
            revealTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(duration))
                if !Task.isCancelled { self?.conceal() }
            }
        } catch { message("Couldn’t open this private clip.") }
    }

    func conceal() {
        revealTask?.cancel()
        revealTask = nil
        if revealed != nil { revealed = nil }
    }

    func lockPrivateClips() {
        conceal()
        authenticationID = nil
        authenticating = false
        session.lock()
        expiry.clear()
    }

    func protect(_ clip: Clip) {
        change { history in
            guard let index = history.clips.firstIndex(where: { $0.storageID == clip.storageID }), !history.clips[index].isPrivate else { return }
            history.clips[index].protect(as: .other)
        }
    }

    func removeProtection(_ clip: Clip) async {
        guard let grant = await authorize(clip, reason: "Remove protection and show this clip in Fold history."), let library else { return }
        do {
            let data = try library.payload(for: clip.id, grant: grant)
            let restored = Clipboard.describe(data, source: clip.source, digest: clip.digest, id: clip.id)
            conceal()
            change { history in
                guard let index = history.clips.firstIndex(where: { $0.storageID == clip.storageID }) else { return }
                history.clips[index].privateKind = nil
                history.clips[index].preview = restored.preview
                history.clips[index].detail = restored.detail
                history.clips[index].thumbnail = restored.thumbnail
            }
        } catch { message("Couldn’t remove protection.") }
    }

    func linkURL(for clip: Clip) -> URL? {
        guard clip.kind == .link, let payload = previewPayload(clip),
              let text = Clipboard.plainText(payload) else { return nil }
        return ClipTransform.webURL(text)
    }

    func existingFileURLs(for clip: Clip) -> [URL] {
        guard clip.kind == .files, let payload = previewPayload(clip) else { return [] }
        return FileClips.resolvedURLs(in: payload).filter { candidate in
            let scoped = candidate.startAccessingSecurityScopedResource()
            defer { if scoped { candidate.stopAccessingSecurityScopedResource() } }
            return FileManager.default.fileExists(atPath: candidate.path)
        }
    }

    func restore(_ requested: Clip, grant: PrivateGrant? = nil, plainText: Bool = false, transform: ClipTransform? = nil,
                 canPublish: () -> Bool = { true }, authorizeFile: (URL) -> URL?) -> Bool {
        guard let library, let clip = history.clips.first(where: { $0.id == requested.id && $0.storageID == requested.storageID }) else { return false }
        let revision = pasteboard.changeCount
        let prior = revision == lastChange ? currentClipID : nil
        let activeTransform = transform ?? (plainText ? .plainText : nil)
        do {
            var payload: Payload
            var updatedBookmarks = false
            if activeTransform == .recognizedText {
                guard !clip.isPrivate, let text = clip.recognizedText,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    message("This image has no recognized text.")
                    return false
                }
                payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]])
            } else {
                payload = try library.payload(for: clip.id, grant: grant)
                if let activeTransform {
                    guard let text = ClipTransform.apply(activeTransform, to: payload, clip: clip) else {
                        switch activeTransform {
                        case .plainText:
                            message("This clip has no plain text.")
                        default:
                            message("Couldn’t apply \(activeTransform.title.lowercased()) to this clip.")
                        }
                        return false
                    }
                    payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]])
                }
            }
            let derived = activeTransform != nil && activeTransform != .plainText
            let sensitive = clip.isPrivate || (derived && PrivateKind.classify(payload) != nil)
            let written: Int
            if clip.kind == .files && activeTransform == nil {
                let bookmarks = payload.fileBookmarks
                written = try FileClips.restore(&payload, to: pasteboard, concealed: clip.isPrivate, canPublish: {
                    guard canPublish(), grant?.revoked != true, pasteboard.changeCount == revision else { return false }
                    return history.clips.contains { $0.storageID == clip.storageID && $0.isPrivate == clip.isPrivate }
                }, authorize: authorizeFile)
                updatedBookmarks = payload.fileBookmarks != bookmarks
            } else if canPublish(), let published = Clipboard.publish(payload, to: pasteboard, concealed: sensitive, replacing: revision) {
                written = published
            } else {
                message("Couldn’t copy this clip.")
                return false
            }
            lastChange = written
            pendingCopy = nil
            if activeTransform == nil || payload.digest == clip.digest {
                remember(clip.id, after: prior)
            } else {
                currentClipID = nil
            }
            if sensitive { expiry.arm(sourceID: clip.id, revision: written, seconds: preferences.clipboardSeconds) } else { expiry.cancel() }
            if updatedBookmarks {
                do { try library.savePayload(payload, for: clip.id) }
                catch { message("Copied, but Fold couldn’t save file access for next time.") }
            }
            bumpToFront(clip)
            return true
        } catch CocoaError.userCancelled {
            if grant?.revoked == true { message("Private clips locked. Authenticate again to copy the file.") }
            return false
        } catch {
            message(clip.isPrivate ? "Couldn’t restore this private clip." : "Couldn’t restore this clip. \(error.localizedDescription)")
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

    func renameBoard(_ board: Board, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard board.id != Board.favorites.id, !trimmed.isEmpty,
              !history.boards.contains(where: { $0.id != board.id && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        change { state in
            if let index = state.boards.firstIndex(where: { $0.id == board.id }) { state.boards[index].name = trimmed }
        }
    }

    func moveBoard(_ board: Board, by offset: Int) {
        guard board.id != Board.favorites.id,
              let index = history.boards.firstIndex(where: { $0.id == board.id }),
              history.boards.indices.contains(index + offset), index + offset > 0 else { return }
        change { $0.boards.swapAt(index, index + offset) }
    }

    func add(_ id: UUID, to board: Board) {
        add([id], to: board)
    }

    func add(_ ids: Set<UUID>, to board: Board) {
        guard history.boards.contains(where: { $0.id == board.id }), !ids.isEmpty else { return }
        change { state in
            for index in state.clips.indices where ids.contains(state.clips[index].id) {
                state.clips[index].boards.insert(board.id)
            }
        }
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
        change { state in
            state.boards.removeAll { $0.id == id }
            var demoted: [Clip] = []
            var retained: [Clip] = []
            let anchor = Date.now
            for var clip in state.clips {
                if clip.boards.remove(id) != nil && clip.boards.isEmpty {
                    clip.date = anchor.addingTimeInterval(-TimeInterval(demoted.count) * 0.001)
                    demoted.append(clip)
                } else {
                    retained.append(clip)
                }
            }
            state.clips = demoted + retained
        }
        if boardID == id && !history.boards.contains(where: { $0.id == id }) { boardID = nil }
    }

    func clearUnpinned(_ scope: ClearScope? = nil) {
        undoTask?.cancel()
        undoItem = nil
        removeByHand { $0.clips.removeAll { $0.boards.isEmpty && (scope?.includes($0) ?? true) } }
        if let currentClipID, !history.clips.contains(where: { $0.id == currentClipID }) {
            self.currentClipID = nil
        }
    }

    private func applyHistoryLimit(previous: HistoryLimit) {
        guard let library else { return }
        let cap = historyLimit.maxUnpinned
        let previousCap = previous.maxUnpinned
        let lowered = historyLimit.isLower(than: previous)
        do {
            try library.update { state in
                state.unpinnedLimit = cap
                if lowered {
                    Library.trimByCount(&state, maxUnpinned: cap)
                }
            }
            history = library.history
            HistoryLimit.stored = historyLimit
        } catch {
            loadHistoryLimit(from: previousCap)
            message("Couldn’t save changes. \(error.localizedDescription)")
        }
    }

    private func loadHistoryLimit(from cap: Int?) {
        loadingHistoryLimit = true
        historyLimit = HistoryLimit.from(persistedCap: cap)
        loadingHistoryLimit = false
    }

    private func bumpToFront(_ clip: Clip) {
        change {
            guard let index = $0.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            moveToFront(at: index, in: &$0)
        }
    }

    private func moveToFront(at index: Int, in history: inout History) {
        var item = history.clips.remove(at: index)
        item.date = .now
        history.clips.insert(item, at: 0)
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
        guard history.boards.contains(where: { $0.id == board.id }) else { return }
        change {
            guard let index = $0.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            if $0.clips[index].boards.contains(board.id) {
                $0.clips[index].boards.remove(board.id)
                if $0.clips[index].boards.isEmpty {
                    moveToFront(at: index, in: &$0)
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
        guard history.clips.contains(where: { $0.id == clip.id && $0.storageID == clip.storageID }) else { return }
        let cards = visible
        let wasSelected = selected?.id == clip.id
        let snapshot = library?.deletionSnapshot(clip.id)
        removeByHand { $0.clips.removeAll { $0.id == clip.id } }
        guard !history.clips.contains(where: { $0.id == clip.id }) else { return }
        if currentClipID == clip.id { currentClipID = nil }
        undoTask?.cancel()
        undoItem = snapshot
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.undoItem = nil }
        }
        guard wasSelected, let index = cards.firstIndex(where: { $0.id == clip.id }) else { return }
        let remaining = visible
        selection = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
    }

    func undoDelete() {
        guard let undoItem, let library else { return }
        do {
            let restored = try library.undoDeletion(undoItem)
            self.undoItem = nil
            undoTask?.cancel()
            history = library.history
            if let restored {
                selection = restored
                if undoItem.clip.kind == .image && preferences.recognizeText { updateRecognition() }
            } else { message("Newer clips filled your history limit. The clip couldn’t be restored.") }
        } catch { message("Couldn’t restore the deleted clip.") }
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

    // MARK: - Paste Stack

    struct ResolvedStackEntry: Identifiable, Equatable {
        let entry: PasteStackEntry
        let clip: Clip
        var id: UUID { entry.id }
    }

    /// Looks up only the queued clips and stops once it has them all.
    private func queuedClips() -> [UUID: Clip] {
        let queued = Set(pasteStack.entries.map(\.clipID))
        var clips: [UUID: Clip] = [:]
        guard !queued.isEmpty else { return clips }
        for clip in history.clips where queued.contains(clip.id) {
            clips[clip.id] = clip
            if clips.count == queued.count { break }
        }
        return clips
    }

    private func resolveStack() {
        let clips = queuedClips()
        stackEntries = pasteStack.orderedEntries.compactMap { entry in
            clips[entry.clipID].map { ResolvedStackEntry(entry: entry, clip: $0) }
        }
    }

    var nextStackEntry: ResolvedStackEntry? {
        stackEntries.first
    }

    func stackPosition(for clip: Clip) -> Int? {
        pasteStack.nextPosition(of: clip.id)
    }

    @discardableResult
    func startStackRecording() -> Bool {
        guard !paused else {
            message("Resume capture to record a Paste Stack.")
            return false
        }
        stackNotice = nil
        pasteStack.isRecording = true
        return true
    }

    func stopStackRecording() {
        pasteStack.isRecording = false
    }

    @discardableResult
    func toggleStackRecording() -> Bool {
        if pasteStack.isRecording {
            stopStackRecording()
            return false
        }
        return startStackRecording()
    }

    @discardableResult
    func enqueueInStack(_ clip: Clip) -> PasteStackEntry? {
        guard history.clips.contains(where: { $0.id == clip.id }) else { return nil }
        return enqueueInStack(clip.id)
    }

    @discardableResult
    private func enqueueInStack(_ clipID: UUID) -> PasteStackEntry? {
        guard let entry = pasteStack.enqueue(clipID) else {
            stackNotice = "Paste Stack is full. Clip not added."
            return nil
        }
        return entry
    }

    /// Drops entries whose clip is gone. Says so unless the person removed the clip themselves.
    private func pruneStack() {
        guard !pasteStack.entries.isEmpty else { return }
        /// Writing to the stack also resolves it again, so queued clips pick up their edits.
        let dropped = pasteStack.prune(validClipIDs: Set(queuedClips().keys))
        guard dropped > 0, !removingByHand else { return }
        stackNotice = dropped == 1 ? "1 queued clip was removed from history." : "\(dropped) queued clips were removed from history."
    }

    private func removeByHand(_ edit: (inout History) -> Void) {
        let wasQueued = pasteStack.count > 0
        removingByHand = true
        change(edit)
        removingByHand = false
        if wasQueued && pasteStack.entries.isEmpty { pasteStack.isRecording = false }
    }

    func removeFromStack(entryID: UUID) {
        stackNotice = nil
        pasteStack.remove(entryID: entryID)
    }

    @discardableResult
    func consumeStackEntry(entryID: UUID) -> PasteStackEntry? {
        stackNotice = nil
        return pasteStack.consume(entryID: entryID)
    }

    func moveStackEntry(entryID: UUID, by delta: Int) {
        pasteStack.move(entryID: entryID, by: delta)
    }

    func toggleStackOrder() {
        pasteStack.toggleOrder()
        preferences.stackOrder = pasteStack.order
    }

    func clearStack() {
        stackNotice = nil
        pasteStack.clear()
    }
}
