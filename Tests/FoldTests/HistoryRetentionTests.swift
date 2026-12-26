import AppKit
import XCTest
@testable import Fold

final class HistoryRetentionTests: XCTestCase {
    private var savedHistoryLimit: HistoryLimit!

    override func setUp() {
        super.setUp()
        savedHistoryLimit = HistoryLimit.stored
        HistoryLimit.stored = .unlimited
    }

    override func tearDown() {
        HistoryLimit.stored = savedHistoryLimit
        super.tearDown()
    }

    private func tempLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func bigClip(preview: String, age: TimeInterval) -> Clip {
        let id = UUID()
        return Clip(
            id: id,
            digest: id.uuidString,
            matchingDigest: nil,
            payloadID: nil,
            date: Date(timeIntervalSince1970: 1_700_000_000 - age),
            source: "Notes",
            sourceBundleID: nil,
            kind: .text,
            preview: preview,
            detail: "Text",
            thumbnail: nil,
            size: 2 * 1024 * 1024,
            boards: [],
            customName: nil
        )
    }

    private func datedClip(preview: String, age: TimeInterval, boards: Set<UUID> = [], kind: ClipKind = .text) -> Clip {
        var clip = sampleClip(preview: preview, boards: boards)
        clip.date = Date(timeIntervalSince1970: 1_700_000_000 - age)
        if kind != .text {
            return Clip(
                id: clip.id,
                digest: clip.digest,
                matchingDigest: clip.matchingDigest,
                payloadID: clip.payloadID,
                date: clip.date,
                source: clip.source,
                sourceBundleID: clip.sourceBundleID,
                kind: kind,
                preview: clip.preview,
                detail: clip.detail,
                thumbnail: kind == .image ? Data(repeating: 0xAB, count: 64) : nil,
                size: kind == .image ? 2_048 : clip.size,
                boards: clip.boards,
                customName: clip.customName
            )
        }
        return clip
    }

    private func payloadURL(folder: URL, clip: Clip) -> URL {
        folder.appendingPathComponent(clip.storageID.uuidString + ".clip")
    }

    private func writePayload(folder: URL, clip: Clip, body: String = "payload") throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let payload = Payload(items: [["public.utf8-plain-text": Data(body.utf8)]])
        try Library.testCipher.write(payload, to: payloadURL(folder: folder, clip: clip))
    }

    private func stripUnpinnedLimitField(folder: URL) throws {
        let index = folder.appendingPathComponent("History.plist")
        let legacy = try Library.testCipher.read(History.self, from: index)
        for clip in legacy.clips {
            let url = payloadURL(folder: folder, clip: clip)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let value = try Library.testCipher.read(Payload.self, from: url)
            try PropertyListEncoder().encode(value).write(to: url, options: .atomic)
        }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard var plist = try PropertyListSerialization.propertyList(
            from: PropertyListEncoder().encode(legacy),
            format: &format
        ) as? [String: Any] else { return }
        plist.removeValue(forKey: "unpinnedLimit")
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try data.write(to: index, options: Data.WritingOptions.atomic)
    }

    private func historyIndex(folder: URL) -> URL {
        folder.appendingPathComponent("History.plist")
    }

    private func seededTextClip(
        preview: String,
        body: String,
        age: TimeInterval,
        boards: Set<UUID> = []
    ) -> Clip {
        let payload = Payload(items: [["public.utf8-plain-text": Data(body.utf8)]])
        let digest = payload.digest
        var clip = Clipboard.describe(payload, source: "App", digest: digest)
        clip.matchingDigest = payload.textDigest ?? digest
        clip.date = Date(timeIntervalSince1970: 1_700_000_000 - age)
        clip.boards = boards
        return clip
    }

    @MainActor
    private func openStore(folder: URL, seed: (inout History) -> Void) throws -> ShelfStore {
        let library = try Library(folder: folder)
        let store = ShelfStore(library: library)
        store.change(seed)
        return store
    }

    @MainActor
    func testRaisingLimitAfterBoardRemovalNeverWarnsAboutDeletingClips() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.historyLimit = .hundred
        XCTAssertTrue(store.createBoard(named: "Archive"))
        let board = try XCTUnwrap(store.boardID)
        store.change { state in
            state.clips = (0..<501).map { datedClip(preview: "Clip \($0)", age: TimeInterval($0), boards: [board]) }
        }
        store.removeBoard(board)
        XCTAssertEqual(RetentionChange.limit(.hundred).removalCount(in: store), 0)
        XCTAssertEqual(RetentionChange.limit(.fiveHundred).removalCount(in: store), 0)
        store.historyLimit = .fiveHundred
        XCTAssertEqual(store.unpinnedCount, 501)
        XCTAssertEqual(RetentionChange.limit(.hundred).removalCount(in: store), 401)
    }

    @MainActor
    func testUndoingAPinnedDeletionDoesNotTrimOtherClips() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let pinned = try fixture.copy("Keep")
        store.add(pinned.id, to: .favorites)
        store.historyLimit = .hundred
        store.change { state in
            state.clips += (0..<101).map { datedClip(preview: "Clip \($0)", age: TimeInterval($0)) }
        }
        let before = store.history
        store.delete(pinned)
        store.undoDelete()
        XCTAssertEqual(store.unpinnedCount, 101)
        XCTAssertEqual(store.history.clips.map(\.id), before.clips.map(\.id))
    }

    @MainActor
    func testClockRollbackNeverRecordsAnUnrelatedClipOrLeavesAStagedFile() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.historyLimit = .hundred
        store.change { state in
            state.clips = (0..<100).map { index in
                var clip = datedClip(preview: "Future \(index)", age: 0)
                clip.date = .distantFuture
                return clip
            }
        }
        store.startStackRecording()
        fixture.board.clearContents()
        XCTAssertTrue(fixture.board.setString("Just copied", forType: .string))
        store.capture(source: nil)
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Just copied"])
        try fixture.copy("Next copy")
        XCTAssertEqual(store.previousClip?.preview, "Just copied")
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Just copied", "Next copy"])
        let files = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path).filter { $0.hasSuffix(".clip") }
        let live = Set(store.history.clips.map { $0.storageID.uuidString + ".clip" })
        XCTAssertTrue(Set(files).isSubset(of: live))
        XCTAssertEqual(store.unpinnedCount, 100)
    }

    @MainActor
    func testLegacyLibraryWithoutLimitFieldDoesNotPruneOnRelaunch() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pinned = datedClip(preview: "Pinned image", age: 10, boards: [Board.favorites.id], kind: .image)
        var unpinned = (0..<510).map { datedClip(preview: "Clip \($0)", age: TimeInterval($0)) }
        unpinned.insert(pinned, at: 250)
        let store = try openStore(folder: folder) { $0.clips = unpinned }
        XCTAssertEqual(store.history.clips.count, 511)
        try writePayload(folder: folder, clip: pinned, body: "pinned-bytes")
        let sample = try XCTUnwrap(store.history.clips.first { $0.boards.isEmpty })
        try writePayload(folder: folder, clip: sample, body: "loose-bytes")
        try stripUnpinnedLimitField(folder: folder)
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.history.clips.count, 511)
        XCTAssertNil(reopened.history.unpinnedLimit)
        XCTAssertEqual(reopened.historyLimit, .unlimited)
        let migrated = try Library(folder: folder)
        XCTAssertEqual(try migrated.payload(for: pinned.id).items.first?["public.utf8-plain-text"], Data("pinned-bytes".utf8))
        XCTAssertEqual(try migrated.payload(for: sample.id).items.first?["public.utf8-plain-text"], Data("loose-bytes".utf8))
    }

    @MainActor
    func testLoweringLimitKeepsNewestUnpinnedWithPinnedInterleaved() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        var clips: [Clip] = (0..<105).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) }
        let pinned = datedClip(preview: "Pinned", age: 50, boards: [Board.favorites.id])
        let boarded = datedClip(preview: "Boarded", age: 60, boards: [custom.id])
        clips.insert(pinned, at: 20)
        clips.insert(boarded, at: 40)
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.clips = clips
        }
        store.historyLimit = .hundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertTrue(store.history.clips.contains { $0.id == pinned.id })
        XCTAssertTrue(store.history.clips.contains { $0.id == boarded.id })
        let kept = Set(store.history.clips.filter { $0.boards.isEmpty }.map(\.preview))
        for index in 0..<100 {
            XCTAssertTrue(kept.contains("U\(index)"), "missing U\(index)")
        }
        XCTAssertFalse(kept.contains("U104"))
    }

    @MainActor
    func testRecordLoopPastLimitKeepsPinnedAndDropsOldest() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pinnedID = UUID()
        let library = try Library(folder: folder)
        let pinned = Clip(
            id: pinnedID,
            digest: "pinned-digest",
            matchingDigest: "pinned-digest",
            payloadID: nil,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            source: "App",
            sourceBundleID: nil,
            kind: .text,
            preview: "Pinned",
            detail: "Text",
            thumbnail: nil,
            size: 4,
            boards: [Board.favorites.id],
            customName: nil
        )
        try library.update {
            $0.unpinnedLimit = 100
            $0.clips = [pinned] + (0..<100).map { index in
                let digest = "digest-\(index)"
                var clip = Clipboard.describe(
                    Payload(items: [["public.utf8-plain-text": Data("text-\(index)".utf8)]]),
                    source: "App",
                    digest: digest
                )
                clip.matchingDigest = digest
                clip.date = Date(timeIntervalSince1970: 1_700_000_000 - TimeInterval(index))
                return clip
            }
        }
        for round in 0..<5 {
            let body = "fresh-\(round)"
            let payload = Payload(items: [["public.utf8-plain-text": Data(body.utf8)]])
            try library.record(payload, source: "App")
        }
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertTrue(library.history.clips.contains { $0.id == pinnedID })
        XCTAssertEqual(library.history.clips.first?.preview, "fresh-4")
        XCTAssertFalse(library.history.clips.contains { $0.preview == "text-99" })
    }

    @MainActor
    func testRaisingLimitAndUnlimitedDeleteNothing() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pinned = datedClip(preview: "Pinned", age: 1, boards: [Board.favorites.id])
        let clips = (0..<6).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) } + [pinned]
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.historyLimit = .hundred
        store.change { history in
            Library.trimByCount(&history, maxUnpinned: 2)
        }
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 2)
        store.historyLimit = .fiveHundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 2)
        store.historyLimit = .unlimited
        XCTAssertEqual(store.history.clips.count, 3)
        XCTAssertTrue(store.history.clips.contains { $0.id == pinned.id })
    }

    @MainActor
    func testClearAndPruneKeepPinnedPayloadRemovesUnpinned() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pinned = datedClip(preview: "Pinned", age: 1, boards: [Board.favorites.id], kind: .image)
        let loose = datedClip(preview: "Loose", age: 0)
        let store = try openStore(folder: folder) { $0.clips = [loose, pinned] }
        try writePayload(folder: folder, clip: pinned, body: "keep")
        try writePayload(folder: folder, clip: loose, body: "drop")
        store.clearUnpinned()
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: pinned).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: loose).path))
        let extra = datedClip(preview: "Extra", age: 2)
        store.change { $0.clips.append(extra) }
        try writePayload(folder: folder, clip: extra, body: "extra")
        store.historyLimit = .hundred
        store.change { history in
            history.clips = (0..<105).map { datedClip(preview: "Bulk \($0)", age: TimeInterval($0)) } + [pinned]
            history.unpinnedLimit = 100
            Library.trimByCount(&history, maxUnpinned: 100)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: pinned).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: extra).path))
    }

    @MainActor
    func testRemoveBoardAndLastBoardUnpinAtFullCapKeepClip() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        var clips = (0..<100).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) }
        let boarded = datedClip(preview: "Boarded", age: 0, boards: [custom.id])
        clips.insert(boarded, at: 0)
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.unpinnedLimit = 100
            history.clips = clips
        }
        store.removeBoard(custom.id)
        XCTAssertTrue(store.history.clips.contains { $0.preview == "Boarded" })
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 101)
        XCTAssertEqual(store.history.clips.first?.preview, "Boarded")

        let solo = datedClip(preview: "Solo", age: 5, boards: [custom.id])
        store.change { history in
            history.boards = [Board.favorites, custom]
            history.clips = (0..<100).map { datedClip(preview: "Cap \($0)", age: TimeInterval($0)) } + [solo]
            history.unpinnedLimit = 100
        }
        store.toggle(solo, on: custom)
        XCTAssertTrue(store.history.clips.contains { $0.preview == "Solo" })
        XCTAssertEqual(store.history.clips.first?.preview, "Solo")
    }

    @MainActor
    func testRestoreThenLoweringLimitKeepsRestoredClip() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let clips = (0..<105).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ShelfStore(library: try Library(folder: folder), pasteboard: board)
        store.change { $0.clips = clips }
        let target = try XCTUnwrap(store.history.clips.last)
        try writePayload(folder: folder, clip: target, body: "restore-me")
        XCTAssertTrue(store.restore(target, authorizeFile: { $0 }))
        XCTAssertEqual(store.history.clips.first?.id, target.id)
        store.historyLimit = .hundred
        XCTAssertTrue(store.history.clips.contains { $0.id == target.id })
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 100)
    }

    @MainActor
    func testPlistLimitMatchesClipsAfterReload() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try openStore(folder: folder) { $0.clips = (0..<120).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) } }
        store.historyLimit = .fiveHundred
        let blob = try Data(contentsOf: historyIndex(folder: folder))
        let decoded = try Library.testCipher.open(History.self, data: blob, name: "History.plist")
        XCTAssertEqual(decoded.unpinnedLimit, 500)
        XCTAssertEqual(decoded.clips.map(\.id), store.history.clips.map(\.id))
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.historyLimit, .fiveHundred)
        XCTAssertEqual(reopened.history.unpinnedLimit, 500)
        XCTAssertEqual(reopened.history.clips.count, store.history.clips.count)
    }

    @MainActor
    func testClearUnpinnedKeepsPinnedAndPinboardsAndPersists() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        let pinned = datedClip(preview: "Pinned", age: 1, boards: [Board.favorites.id])
        let boarded = datedClip(preview: "Boarded", age: 2, boards: [custom.id])
        let loose = datedClip(preview: "Loose", age: 0)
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
    func testRelaunchDoesNotPruneWhenUnpinnedExceedsCap() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        let clips = (0..<100).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) }
        let boarded = datedClip(preview: "Boarded", age: 0, boards: [custom.id])
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.unpinnedLimit = 100
            history.clips = clips + [boarded]
        }
        try writePayload(folder: folder, clip: boarded, body: "boarded")
        let oldest = try XCTUnwrap(store.history.clips.last { $0.boards.isEmpty })
        try writePayload(folder: folder, clip: oldest, body: "oldest")
        store.toggle(boarded, on: custom)
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 101)
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.history.clips.filter { $0.boards.isEmpty }.count, 101)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: boarded).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: oldest).path))
    }

    @MainActor
    func testRemoveBoardThenCaptureKeepsNewestUnpinned() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        let boardClips = (0..<150).map { datedClip(preview: "B\($0)", age: TimeInterval($0), boards: [custom.id]) }
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.unpinnedLimit = 100
            history.clips = boardClips
        }
        store.removeBoard(custom.id)
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 150)
        let library = try Library(folder: folder)
        try library.record(Payload(items: [["public.utf8-plain-text": Data("fresh".utf8)]]), source: "App")
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertEqual(library.history.clips.first?.preview, "fresh")
        XCTAssertTrue(library.history.clips.contains { $0.preview == "B0" })
        XCTAssertFalse(library.history.clips.contains { $0.preview == "B149" })
    }

    func testDuplicateRecordAtCapKeepsCountAndMovesToFront() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        try library.update { $0.unpinnedLimit = 100 }
        var payloads: [Payload] = []
        for index in 0..<100 {
            let payload = Payload(items: [["public.utf8-plain-text": Data("text-\(index)".utf8)]])
            payloads.append(payload)
            try library.record(payload, source: "App")
        }
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        try library.record(payloads[99], source: "App")
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertEqual(library.history.clips.first?.preview, "text-99")
        XCTAssertTrue(library.history.clips.contains { $0.preview == "text-0" })
    }

    func testDuplicateRecordOverCapTrimsOldest() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        try library.update {
            $0.unpinnedLimit = 100
            $0.clips = (0..<101).map { index in
                seededTextClip(preview: "text-\(index)", body: "text-\(index)", age: TimeInterval(index))
            }
        }
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 101)
        try library.record(Payload(items: [["public.utf8-plain-text": Data("text-50".utf8)]]), source: "App")
        XCTAssertEqual(library.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertEqual(library.history.clips.first?.preview, "text-50")
        XCTAssertTrue(library.history.clips.contains { $0.preview == "text-0" })
        XCTAssertFalse(library.history.clips.contains { $0.preview == "text-100" })
    }

    @MainActor
    func testRemoveLargeBoardThenRaiseLimitKeepsClipsAndPayloads() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        let boardClips = (0..<500).map { datedClip(preview: "B\($0)", age: TimeInterval($0), boards: [custom.id]) }
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.unpinnedLimit = 100
            history.clips = boardClips
        }
        try writePayload(folder: folder, clip: boardClips[0], body: "head")
        try writePayload(folder: folder, clip: boardClips[499], body: "tail")
        store.removeBoard(custom.id)
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 500)
        store.historyLimit = .fiveHundred
        XCTAssertEqual(store.history.clips.count, 500)
        store.historyLimit = .unlimited
        XCTAssertEqual(store.history.clips.count, 500)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: boardClips[0]).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadURL(folder: folder, clip: boardClips[499]).path))
    }

    @MainActor
    func testRaiseLimitOverByteCapDoesNotTrim() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let custom = Board(id: UUID(), name: "Work")
        var clips = (0..<100).map { bigClip(preview: "Big \($0)", age: TimeInterval($0)) }
        var boarded = bigClip(preview: "Boarded", age: 0)
        boarded.boards = [custom.id]
        clips.insert(boarded, at: 0)
        let store = try openStore(folder: folder) { history in
            history.boards.append(custom)
            history.unpinnedLimit = 100
            history.clips = clips
        }
        store.toggle(boarded, on: custom)
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 101)
        store.historyLimit = .fiveHundred
        XCTAssertEqual(store.history.clips.count, 101)
        store.historyLimit = .unlimited
        XCTAssertEqual(store.history.clips.count, 101)
    }

    @MainActor
    func testLoweringUnlimitedToFiveThousandOverByteCapKeepsAll() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let clips = (0..<80).map { bigClip(preview: "Big \($0)", age: TimeInterval($0)) }
        let store = try openStore(folder: folder) { history in
            history.unpinnedLimit = nil
            history.clips = clips
        }
        XCTAssertEqual(store.historyLimit, .unlimited)
        store.historyLimit = .fiveThousand
        XCTAssertEqual(store.history.clips.count, 80)
        XCTAssertEqual(store.history.unpinnedLimit, 5_000)
    }

    @MainActor
    func testRelaunchDoesNotApplyByteCap() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let clips = (0..<200).map { bigClip(preview: "Big \($0)", age: TimeInterval($0)) }
        let store = try openStore(folder: folder) { history in
            history.unpinnedLimit = 100
            history.clips = clips
        }
        XCTAssertEqual(store.history.clips.count, 200)
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.history.clips.count, 200)
    }

    @MainActor
    func testRelaunchKeepsPlistAfterLimitWasLowered() throws {
        let folder = tempLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pinned = datedClip(preview: "Pinned", age: 5, boards: [Board.favorites.id])
        let clips = (0..<120).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) } + [pinned]
        let store = try openStore(folder: folder) { $0.clips = clips }
        store.historyLimit = .hundred
        XCTAssertEqual(store.history.clips.filter { $0.boards.isEmpty }.count, 100)
        let reopened = try ShelfStore(library: Library(folder: folder))
        XCTAssertEqual(reopened.historyLimit, .hundred)
        XCTAssertEqual(reopened.history.unpinnedLimit, 100)
        XCTAssertEqual(reopened.history.clips.filter { $0.boards.isEmpty }.count, 100)
        XCTAssertTrue(reopened.history.clips.contains { $0.id == pinned.id })
    }

    func testPinnedExcludedFromLimitCount() throws {
        var history = History()
        history.clips = (0..<3).map { datedClip(preview: "U\($0)", age: TimeInterval($0)) }
        if var last = history.clips.last {
            last.boards.insert(Board.favorites.id)
            history.clips[history.clips.count - 1] = last
        }
        Library.trim(&history, maxUnpinned: 2)
        XCTAssertEqual(history.clips.count, 3)
        XCTAssertEqual(history.clips.filter { $0.boards.isEmpty }.count, 2)
    }
}
