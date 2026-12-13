import Foundation

struct DeletedClip {
    let clip: Clip
    fileprivate let encrypted: Data?
}

final class Library {
    private(set) var history: History
    private let folder: URL
    private let cipher: HistoryCipher
    private var index: URL { folder.appendingPathComponent("History.plist") }
    private let file = FileManager.default

    static func open(folder: URL, keychain: any HistoryKeyProvider = HistoryKeychain()) throws -> Library {
        let index = folder.appendingPathComponent("History.plist")
        let file = FileManager.default
        let mayCreateKey: Bool
        if file.fileExists(atPath: index.path) {
            let bytes = try Data(contentsOf: index, options: .mappedIfSafe)
            mayCreateKey = !HistoryCipher.isSealed(bytes)
            if mayCreateKey, (try? PropertyListDecoder().decode(History.self, from: bytes)) == nil {
                throw HistoryError.damaged
            }
        } else {
            if file.fileExists(atPath: folder.path) { try requireEmptyLibrary(folder) }
            mayCreateKey = true
        }
        return try Library(folder: folder, cipher: HistoryCipher(key: keychain.key(create: mayCreateKey)))
    }

    private static func requireEmptyLibrary(_ folder: URL) throws {
        guard try !FileManager.default.contentsOfDirectory(atPath: folder.path).contains(where: { $0.hasSuffix(".clip") }) else {
            throw HistoryError.missingIndex
        }
    }

    init(folder: URL, cipher: HistoryCipher) throws {
        self.folder = folder
        self.cipher = cipher
        history = History()
        try file.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if file.fileExists(atPath: index.path) {
            let bytes = try Data(contentsOf: index)
            if HistoryCipher.isSealed(bytes) {
                history = try cipher.open(History.self, data: bytes, name: index.lastPathComponent)
            } else {
                try migrateLegacyIndex(bytes)
            }
        } else {
            try Self.requireEmptyLibrary(folder)
            try cipher.write(history, to: index)
        }
        let live = Set(history.clips.map { payloadURL($0.storageID).lastPathComponent })
        for url in try file.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.pathExtension == "clip" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil && !live.contains(url.lastPathComponent) {
            try file.removeItem(at: url)
        }
    }

    private func payloadURL(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".clip") }

    /// Stage the new payloads under fresh IDs. The original files remain usable until the atomic index commit.
    private func migrateLegacyIndex(_ bytes: Data) throws {
        var legacy = try PropertyListDecoder().decode(History.self, from: bytes)
        var staged: [URL] = []
        var committed = false
        defer {
            if !committed { for url in staged { try? file.removeItem(at: url) } }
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
        Self.trim(&next, maxUnpinned: next.unpinnedLimit)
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
            if item.encrypted != nil { try? file.removeItem(at: url) }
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
        for clip in removed { try? file.removeItem(at: payloadURL(clip.storageID)) }
    }

    @discardableResult
    func record(_ payload: Payload, source: String, sourceBundleID: String? = nil, includePrivate: Bool = true) throws -> Clip? {
        let digest = payload.digest
        let key = payload.textDigest ?? digest
        let position = history.clips.firstIndex { $0.matchingDigest == key || $0.digest == digest }
        let existing = position.map { history.clips[$0] }
        let category = existing?.privateKind ?? PrivateKind.classify(payload)
        guard includePrivate || category == nil else { return nil }
        if let position, let existing, existing.matchingDigest != nil, existing.digest == digest,
           file.fileExists(atPath: payloadURL(existing.storageID).path) {
            if let bookmarks = payload.fileBookmarks {
                let id = existing.id
                var stored = try readPayload(existing.storageID)
                for (index, data) in bookmarks { stored.saveBookmark(data, at: index) }
                try savePayload(stored, for: id)
            }
            try update {
                var clip = $0.clips.remove(at: position)
                clip.date = .now
                clip.source = source
                clip.sourceBundleID = sourceBundleID
                if let category { clip.protect(as: category) }
                $0.clips.insert(clip, at: 0)
                Self.trim(&$0, maxUnpinned: $0.unpinnedLimit)
            }
            return history.clips.first
        }
        var clip = Clipboard.describe(payload, source: source, digest: digest, id: existing?.id ?? UUID())
        clip.matchingDigest = key
        clip.sourceBundleID = sourceBundleID
        if let existing {
            clip.boards = existing.boards
            clip.customName = existing.customName
            clip.payloadID = UUID()
        }
        if let category { clip.protect(as: category) }
        let url = payloadURL(clip.storageID)
        try cipher.write(payload, to: url)
        do {
            try update {
                if let position { $0.clips.remove(at: position) }
                $0.clips.insert(clip, at: 0)
                Self.trim(&$0, maxUnpinned: $0.unpinnedLimit)
            }
        } catch {
            try? file.removeItem(at: url)
            throw error
        }
        return history.clips.first
    }

    static func trimByCount(_ history: inout History, maxUnpinned: Int?) {
        guard let maxUnpinned else { return }
        let unpinned = history.clips.filter { $0.boards.isEmpty }.sorted { $0.date > $1.date }
        guard unpinned.count > maxUnpinned else { return }
        let dropIDs = Set(unpinned.dropFirst(maxUnpinned).map(\.id))
        history.clips.removeAll { $0.boards.isEmpty && dropIDs.contains($0.id) }
    }

    static func trim(_ history: inout History, maxUnpinned: Int?) {
        trimByCount(&history, maxUnpinned: maxUnpinned)
        let unpinned = history.clips.filter { $0.boards.isEmpty }.sorted { $0.date > $1.date }
        var bytes = 0
        var keep = Set<UUID>()
        for clip in unpinned {
            bytes += clip.size
            if bytes <= 256 * 1024 * 1024 { keep.insert(clip.id) }
        }
        history.clips.removeAll { $0.boards.isEmpty && !keep.contains($0.id) }
    }
}
