import AppKit

enum FileClips {
    private static let type = NSPasteboard.PasteboardType.fileURL.rawValue

    static func capture(_ urls: [URL]) -> Payload {
        var payload = Payload(items: urls.map { [type: Data($0.absoluteString.utf8)] })
        for (index, url) in urls.enumerated() {
            if let bookmark = bookmark(for: url, userSelected: false) { payload.saveBookmark(bookmark, at: index) }
        }
        return payload
    }

    private static func inPrivateUserFolder(_ url: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage"].contains {
            let folder = home.appendingPathComponent($0).path
            return path == folder || path.hasPrefix(folder + "/")
        }
    }

    private static func bookmark(for url: URL, userSelected: Bool) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard scoped || userSelected || !inPrivateUserFolder(url) else { return nil }
        return try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                     includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func resolvedURLs(in payload: Payload) -> [URL] {
        payload.items.indices.compactMap { resolve(payload, at: $0)?.url }
    }

    private static func resolve(_ payload: Payload, at index: Int) -> (url: URL, stale: Bool)? {
        guard let bytes = payload.items[index][type], let original = URL(dataRepresentation: bytes, relativeTo: nil),
              original.isFileURL else { return nil }
        var stale = false
        guard let bookmark = payload.fileBookmarks?[index],
              let saved = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &stale),
              saved.isFileURL else { return (original, false) }
        return (saved, stale)
    }

    @discardableResult
    static func restore(_ payload: inout Payload, to board: NSPasteboard, concealed: Bool = false,
                        canPublish: () -> Bool = { true },
                        authorize: (URL) -> URL?) throws -> Int {
        let staging = NSPasteboard.withUniqueName()
        defer { staging.releaseGlobally() }
        var urls: [URL] = []
        var activeScopes: [URL] = []
        defer { for url in activeScopes { url.stopAccessingSecurityScopedResource() } }

        for index in payload.items.indices {
            guard var (url, stale) = resolve(payload, at: index) else { throw CocoaError(.fileReadCorruptFile) }
            let scoped = url.startAccessingSecurityScopedResource()
            if scoped { activeScopes.append(url) }
            var userSelected = false
            if try !canShare(url, on: staging) {
                guard let chosen = authorize(url) else { throw CocoaError(.userCancelled) }
                guard chosen.standardizedFileURL == url.standardizedFileURL else {
                    throw RestoreError("Select the original item “\(url.lastPathComponent)”.")
                }
                url = chosen
                if url.startAccessingSecurityScopedResource() { activeScopes.append(url) }
                guard try canShare(url, on: staging) else {
                    throw RestoreError("macOS couldn’t make “\(url.lastPathComponent)” available to Finder.")
                }
                userSelected = true
                stale = true
            }
            if stale, let data = bookmark(for: url, userSelected: userSelected) {
                payload.saveBookmark(data, at: index)
            }
            urls.append(url)
        }

        guard !urls.isEmpty, let written = try publish(urls, to: board, concealed: concealed, canPublish: canPublish) else {
            throw RestoreError("macOS couldn’t put the selected files on the clipboard.")
        }
        return written
    }

    private static func canShare(_ url: URL, on staging: NSPasteboard) throws -> Bool {
        let accessible = try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileReadInvalidFileName) }
            var info = stat()
            guard stat(path, &info) == 0 else {
                switch errno {
                case EACCES, EPERM: return false
                case ENOENT, ENOTDIR:
                    throw RestoreError("The original file is unavailable. Locate it in Finder and copy it again.")
                default: throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
            return true
        }
        guard accessible else { return false }
        staging.declareTypes([.fileURL], owner: nil)
        return staging.setData(url.dataRepresentation, forType: .fileURL)
            && staging.data(forType: .fileURL) == url.dataRepresentation
    }

    /// Publishes file URLs and verifies each item round-trips through the pasteboard server.
    private static func publish(_ urls: [URL], to board: NSPasteboard, concealed: Bool, canPublish: () -> Bool) throws -> Int? {
        let objects: [NSPasteboardWriting] = urls.map { url in
            guard concealed else { return url as NSURL }
            let item = NSPasteboardItem()
            item.setData(url.dataRepresentation, forType: .fileURL)
            item.setData(Data(), forType: Clipboard.concealedType)
            return item
        }
        guard canPublish() else { throw CocoaError(.userCancelled) }
        let written = board.clearContents()
        guard board.writeObjects(objects),
              board.types?.contains(.fileURL) == true,
              let items = board.pasteboardItems, items.count == urls.count else { return nil }
        let matches = zip(items, urls).allSatisfy { item, expected in
            guard let data = item.data(forType: .fileURL),
                  let received = URL(dataRepresentation: data, relativeTo: nil) else { return false }
            return received.standardizedFileURL == expected.standardizedFileURL
        }
        return matches && board.changeCount == written ? written : nil
    }

    private struct RestoreError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
