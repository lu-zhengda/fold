import XCTest
@testable import Fold

final class HistoryRetentionTests: XCTestCase {
    private func tempLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func makeClips(count: Int, pinLast: Bool = false) -> [Clip] {
        var clips = (0..<count).map { index in
            sampleClip(preview: "Clip \(index)")
        }
        if pinLast, var last = clips.last {
            last.boards.insert(Board.favorites.id)
            clips[clips.count - 1] = last
        }
        return clips
    }

    @MainActor
    private func openStore(folder: URL, seed: (inout History) -> Void) throws -> ShelfStore {
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        store.change(seed)
        return store
    }

    @MainActor
    func testClearUnpinnedKeepsPinnedAndPinboardsAndPersists() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        let pinned = sampleClip(preview: "Pinned", boards: [Board.favorites.id])
        let boarded = sampleClip(preview: "Boarded", boards: [custom.id])
        let loose = sampleClip(preview: "Loose")
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.clips = [loose, boarded, pinned]
        }
        store.clearUnpinned()
        XCTAssertEqual(Set(store.history.clips.map(\.id)), Set([pinned.id, boarded.id]))
        let reopened = try Library(folder: folder)
        XCTAssertEqual(Set(reopened.history.clips.map(\.id)), Set([pinned.id, boarded.id]))
        XCTAssertEqual(reopened.history.boards.map(\.id), [Board.favorites.id, custom.id])
    }

    @MainActor
    func testLoweringLimitPrunesOldestUnpinnedFirst() throws {
        let folder = tempLibrary()
        defer {
            HistoryLimit.stored = .unlimited
            try? FileManager.default.removeItem(at: folder)
        }
        HistoryLimit.stored = .unlimited
        let pinned = sampleClip(preview: "Pinned", boards: [Board.favorites.id])
        let clips = makeClips(count: 5) + [pinned]
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.historyLimit = .hundred
        store.change { history in
            Library.trim(&history, maxUnpinned: 2)
        }
        let unpinned = store.history.clips.filter { $0.boards.isEmpty }
        XCTAssertEqual(unpinned.count, 2)
        XCTAssertEqual(Set(unpinned.map(\.preview)), Set(["Clip 0", "Clip 1"]))
        XCTAssertTrue(store.history.clips.contains { $0.id == pinned.id })
    }

    @MainActor
    func testHistoryLimitPickerPrunesWhenLowered() throws {
        let folder = tempLibrary()
        defer {
            HistoryLimit.stored = .unlimited
            try? FileManager.default.removeItem(at: folder)
        }
        HistoryLimit.stored = .unlimited
        let clips = makeClips(count: 120)
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.historyLimit = .hundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 100)
    }

    @MainActor
    func testRaisingLimitAndUnlimitedDeleteNothing() throws {
        let folder = tempLibrary()
        defer {
            HistoryLimit.stored = .unlimited
            try? FileManager.default.removeItem(at: folder)
        }
        HistoryLimit.stored = .unlimited
        let clips = makeClips(count: 6)
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.change { history in
            Library.trim(&history, maxUnpinned: 2)
        }
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 2)
        store.historyLimit = .fiveHundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 2)
        store.historyLimit = .unlimited
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 2)
        XCTAssertEqual(store.history.clips.count, 2)
    }

    @MainActor
    func testPinnedExcludedFromLimitCount() throws {
        var history = History()
        history.clips = makeClips(count: 3, pinLast: true)
        Library.trim(&history, maxUnpinned: 2)
        XCTAssertEqual(history.clips.count, 3)
        XCTAssertEqual(history.clips.filter { $0.boards.isEmpty }.count, 2)
    }

    func testRecordPrunesWhenOverLimit() throws {
        let folder = tempLibrary()
        defer {
            HistoryLimit.stored = .unlimited
            try? FileManager.default.removeItem(at: folder)
        }
        HistoryLimit.stored = .hundred
        let library = try Library(folder: folder)
        for index in 0..<102 {
            let digest = "digest-\(index)"
            let payload = Payload(items: [["public.utf8-plain-text": Data("text-\(index)".utf8)]])
            var clip = Clipboard.describe(payload, source: "App", digest: digest)
            clip.matchingDigest = digest
            try library.update { $0.clips.append(clip) }
        }
        let incoming = Payload(items: [["public.utf8-plain-text": Data("fresh".utf8)]])
        try library.record(incoming, source: "App")
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertEqual(library.history.clips.first?.preview, "fresh")
    }

    @MainActor
    func testLoweringStoredLimitPrunesOnRelaunch() throws {
        let folder = tempLibrary()
        defer {
            HistoryLimit.stored = .unlimited
            try? FileManager.default.removeItem(at: folder)
        }
        HistoryLimit.stored = .unlimited
        let pinned = sampleClip(preview: "Pinned", boards: [Board.favorites.id])
        let clips = makeClips(count: 120) + [pinned]
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.historyLimit = .hundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 100)
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.historyLimit, .hundred)
        XCTAssertEqual(reopened.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertTrue(reopened.history.clips.contains { $0.id == pinned.id })
    }
}
