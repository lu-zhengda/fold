import Foundation

struct DeletedClip {
    var clip: Clip
    fileprivate let encrypted: Data?
}

final class Library {
    private(set) var history: History
    private let folder: URL
    private let cipher: HistoryCipher
    private var index: URL { folder.appendingPathComponent("History.plist") }
    private let file = FileManager.default

    private static let byteLimit = 256 * 1024 * 1024

    /// Lock the directory because atomic index replacement changes the index inode.
    /// Closing the descriptor (including on process exit) releases the lock.
    private var directoryLock: FileHandle?

    static func open(folder: URL, keychain: any HistoryKeyProvider = HistoryKeychain()) throws -> Library {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let descriptor = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_EXLOCK | O_NONBLOCK)
        guard descriptor >= 0 else {
            if errno == EWOULDBLOCK { throw HistoryError.inUse }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let lock = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let library = try Library(folder: folder) { create in
            HistoryCipher(key: try keychain.key(create: create))
        }
        library.directoryLock = lock
        return library
    }

    convenience init(folder: URL, cipher: HistoryCipher) throws {
        try self.init(folder: folder) { _ in cipher }
    }

    /// Validate the same snapshot we load, before creating a key, migrating files or deleting orphans.
    private init(folder: URL, makeCipher: (Bool) throws -> HistoryCipher) throws {
        self.folder = folder
        let index = folder.appendingPathComponent("History.plist")
        try file.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if file.fileExists(atPath: index.path) {
            let bytes = try Data(contentsOf: index, options: .mappedIfSafe)
            if HistoryCipher.isSealed(bytes) {
                cipher = try makeCipher(false)
                history = try Self.validated(cipher.open(History.self, data: bytes, name: index.lastPathComponent))
            } else {
                guard let legacy = try? PropertyListDecoder().decode(History.self, from: bytes) else {
                    throw HistoryError.damaged
                }
                history = try Self.validated(legacy)
                cipher = try makeCipher(true)
                try migrateLegacyIndex()
            }
        } else {
            guard try !file.contentsOfDirectory(atPath: folder.path).contains(where: { $0.hasSuffix(".clip") }) else {
                throw HistoryError.missingIndex
            }
            history = History()
            cipher = try makeCipher(true)
            try cipher.write(history, to: index)
        }
        let live = Set(history.clips.map(\.storageID))
        for url in try file.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.pathExtension == "clip" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !live.contains(id),
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try removePayload(at: url)
        }
    }

    private static func validated(_ history: History) throws -> History {
        guard (history.unpinnedLimit ?? 1) > 0,
              Set(history.clips.map(\.id)).count == history.clips.count,
              Set(history.clips.map(\.storageID)).count == history.clips.count,
              Set(history.boards.map(\.id)).count == history.boards.count,
              history.clips.allSatisfy({ (0...byteLimit).contains($0.size) }) else { throw HistoryError.damaged }
        return history
    }

    /// Never recurse into a directory that happens to have a payload name.
    private func removePayload(at url: URL) throws {
        if unlink(url.path) != 0 && errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func payloadURL(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".clip") }

    /// Stage the new payloads under fresh IDs. The original files remain usable until the atomic index commit.
    private func migrateLegacyIndex() throws {
        var legacy = history
        var staged: [URL] = []
        var committed = false
        defer {
            if !committed { for url in staged { try? removePayload(at: url) } }
        }
        var clips: [Clip] = []
        var positions: [String: Int] = [:]
        for var clip in legacy.clips {
            let original = payloadURL(clip.storageID)
            if file.fileExists(atPath: original.path) {
                let payload = try PropertyListDecoder().decode(Payload.self, from: Data(contentsOf: original))
                guard !payload.items.isEmpty, !payload.items.contains(where: \.isEmpty) else { throw HistoryError.damaged }
                if clip.matchingDigest == nil { clip.matchingDigest = payload.textDigest ?? clip.digest }
                if let category = clip.privateKind ?? PrivateKind.classify(payload) ?? PrivateKind.classify(clip.preview) {
                    clip.protect(as: category)
                }
                clip.payloadID = UUID()
                let destination = payloadURL(clip.storageID)
                try cipher.write(payload, to: destination)
                staged.append(destination)
                let verified = try readPayload(clip.storageID)
                guard verified.items == payload.items, verified.fileBookmarks == payload.fileBookmarks,
                      verified.concealed == payload.concealed else { throw HistoryError.damaged }
            } else if let category = PrivateKind.classify(clip.preview) {
                clip.protect(as: category)
            }
            if let key = clip.matchingDigest, let position = positions[key] {
                if !file.fileExists(atPath: payloadURL(clips[position].storageID).path),
                   file.fileExists(atPath: payloadURL(clip.storageID).path) {
                    let newest = clips[position]
                    if newest.digest == clip.digest {
                        clips[position].payloadID = clip.storageID
                    } else {
                        clip.date = newest.date
                        clip.source = newest.source
                        clip.sourceBundleID = newest.sourceBundleID
                        if let name = newest.customName { clip.customName = name }
                        clip.mergeMetadata(from: newest)
                        clips[position] = clip
                        continue
                    }
                }
                clips[position].mergeMetadata(from: clip)
            } else {
                if let key = clip.matchingDigest { positions[key] = clips.count }
                clips.append(clip)
            }
        }
        legacy.clips = clips
        try cipher.write(legacy, to: index)
        committed = true
        history = legacy
    }

    private func readPayload(_ storageID: UUID) throws -> Payload {
        try cipher.read(Payload.self, from: payloadURL(storageID))
    }

    func payload(for id: UUID, grant: PrivateGrant? = nil) throws -> Payload {
        guard let clip = history.clips.first(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        guard !clip.isPrivate || grant?.permits(clip) == true else { throw HistoryError.locked }
        return try readPayload(clip.storageID)
    }

    func savePayload(_ payload: Payload, for id: UUID) throws {
        guard let clip = history.clips.first(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        try cipher.write(payload, to: payloadURL(clip.storageID))
    }

    func deletionSnapshot(_ id: UUID) -> DeletedClip? {
        guard let clip = history.clips.first(where: { $0.id == id }) else { return nil }
        let url = payloadURL(clip.storageID)
        let data = try? Data(contentsOf: url)
        guard data != nil || !file.fileExists(atPath: url.path) else { return nil }
        return DeletedClip(clip: clip, encrypted: data)
    }

    func undoDeletion(_ item: DeletedClip) throws -> UUID? {
        var clip = item.clip
        clip.boards.formIntersection(history.boards.map(\.id))
        if let position = history.clips.firstIndex(where: { $0.id == clip.id || $0.digest == clip.digest ||
            (clip.matchingDigest != nil && $0.matchingDigest == clip.matchingDigest) }) {
            try update { $0.clips[position].mergeMetadata(from: clip) }
            return history.clips[position].id
        }
        var next = history
        let position = next.clips.firstIndex { $0.date <= clip.date } ?? next.clips.count
        next.clips.insert(clip, at: position)
        if clip.boards.isEmpty { Self.trim(&next, maxUnpinned: next.unpinnedLimit) }
        guard next.clips.contains(where: { $0.id == clip.id }) else { return nil }
        let url = payloadURL(clip.storageID)
        if let data = item.encrypted {
            _ = try cipher.open(Payload.self, data: data, name: url.lastPathComponent)
            try data.write(to: url, options: .atomic)
        }
        do {
            try update { $0 = next }
            return clip.id
        } catch {
            if item.encrypted != nil { try? removePayload(at: url) }
            throw error
        }
    }

    func update(_ change: (inout History) -> Void) throws {
        var next = history
        change(&next)
        guard next != history else { return }
        try cipher.write(next, to: index)
        let retained = Set(next.clips.map(\.storageID))
        let removed = history.clips.filter { !retained.contains($0.storageID) }
        history = next
        for clip in removed { try? removePayload(at: payloadURL(clip.storageID)) }
    }

    @discardableResult
    func record(_ payload: Payload, source: String, sourceBundleID: String? = nil, includePrivate: Bool = true) throws -> Clip? {
        guard !payload.items.isEmpty, !payload.items.contains(where: \.isEmpty),
              payload.size <= Self.byteLimit else { throw HistoryError.damaged }
        let digest = payload.digest
        let key = payload.textDigest ?? digest
        let position = history.clips.firstIndex { $0.matchingDigest == key || $0.digest == digest }
        let existing = position.map { history.clips[$0] }
        let category = existing?.privateKind ?? PrivateKind.classify(payload)
        guard includePrivate || category == nil else { return nil }
        var clip: Clip
        var staged: URL?
        if let existing, existing.matchingDigest != nil, existing.digest == digest,
           var stored = try? readPayload(existing.storageID) {
            if let bookmarks = payload.fileBookmarks {
                for (index, data) in bookmarks { stored.saveBookmark(data, at: index) }
                try savePayload(stored, for: existing.id)
            }
            clip = existing
            clip.date = .now
            clip.source = source
        } else {
            clip = Clipboard.describe(payload, source: source, digest: digest, id: existing?.id ?? UUID())
            clip.matchingDigest = key
            if let existing {
                clip.boards = existing.boards
                clip.customName = existing.customName
                clip.payloadID = UUID()
            }
            let url = payloadURL(clip.storageID)
            try cipher.write(payload, to: url)
            staged = url
        }
        clip.sourceBundleID = sourceBundleID
        if let category { clip.protect(as: category) }
        do {
            try update {
                if let position { $0.clips.remove(at: position) }
                $0.clips.insert(clip, at: 0)
                Self.trim(&$0, maxUnpinned: $0.unpinnedLimit, asOf: clip.date)
            }
        } catch {
            if let staged { try? removePayload(at: staged) }
            throw error
        }
        return clip
    }

    static func trimByCount(_ history: inout History, maxUnpinned: Int?) {
        guard let maxUnpinned, history.clips.count > maxUnpinned else { return }
        trim(&history, maxUnpinned: maxUnpinned, byteBudget: .max)
    }

    /// Rank by date, preserving display order for ties. After a clock rollback, use
    /// the observed history order until the clock catches up with future-dated clips.
    static func trim(_ history: inout History, maxUnpinned: Int?, asOf now: Date = .now, byteBudget: Int = byteLimit) {
        let cap = maxUnpinned ?? Int.max
        var count = 0
        var bytes = 0
        for clip in history.clips where clip.boards.isEmpty {
            count += 1
            bytes += clip.size
            if count > cap || bytes > byteBudget { break }
        }
        guard count > cap || bytes > byteBudget else { return }

        var ranked = history.clips.filter { $0.boards.isEmpty }
        if !ranked.contains(where: { $0.date > now }) {
            ranked.sort { $0.date > $1.date }
        }
        var remaining = byteBudget
        var keep = Set<UUID>()
        for clip in ranked.prefix(cap) {
            guard clip.size <= remaining else { break }
            remaining -= clip.size
            keep.insert(clip.id)
        }
        history.clips.removeAll { $0.boards.isEmpty && !keep.contains($0.id) }
    }
}
