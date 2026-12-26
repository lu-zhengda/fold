import AppKit
import XCTest
@testable import Fold

@MainActor
final class RecoveryTests: XCTestCase {
    func testDeletionClearsSensitiveTransformsOnlyWhileOwned() async throws {
        for derived in [false, true] {
            for clear in [false, true] {
                for foreign in [false, true] {
                    let fixture = try SampleShelf()
                    defer { fixture.finish() }
                    let store = fixture.store
                    let text = "Verification code 123456"
                    if derived {
                        try fixture.copy(Data(text.utf8).base64EncodedString())
                    } else {
                        let rich = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8),
                                                    NSPasteboard.PasteboardType.html.rawValue: Data("<b>Sample</b>".utf8)]])
                        XCTAssertTrue(Clipboard.write(rich, to: fixture.board))
                        store.capture(source: nil)
                    }
                    let clip = try XCTUnwrap(store.selected)
                    let grant = await store.authorize(clip, reason: "Test")
                    XCTAssertTrue(store.restore(clip, grant: grant, transform: derived ? .decodeBase64 : .plainText, authorizeFile: { _ in nil }))
                    XCTAssertEqual(fixture.board.string(forType: .string), text)
                    XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
                    XCTAssertNil(store.previousClip)
                    if foreign {
                        fixture.board.clearContents()
                        fixture.board.setString("New", forType: .string)
                    }
                    if clear { store.clearUnpinned() } else { store.delete(clip) }
                    XCTAssertEqual(fixture.board.string(forType: .string), foreign ? "New" : nil)
                }
            }
        }
    }

    func testPlainTextHonorsRemovedProtection() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Verification code 123456")
        await fixture.store.removeProtection(clip)
        let unlocked = try XCTUnwrap(fixture.store.selected)
        XCTAssertFalse(unlocked.isPrivate)
        XCTAssertTrue(fixture.store.restore(unlocked, plainText: true, authorizeFile: { _ in nil }))
        XCTAssertFalse(fixture.board.types?.contains(Clipboard.concealedType) == true)
        fixture.store.lockPrivateClips()
        XCTAssertEqual(fixture.board.string(forType: .string), "Verification code 123456")
    }

    func testPauseBeforePollPreservesUnfinishedCut() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        fixture.board.clearContents()
        store.paused = true
        store.paused = false
        store.capture(source: nil)
        XCTAssertTrue(store.copyPending)
        fixture.board.setString("Skipped", forType: .string)
        store.capture(source: nil)
        XCTAssertFalse(store.copyPending)
        XCTAssertTrue(store.history.clips.isEmpty)
    }

    func testDuplicateBoardIDsRejectBeforeCleanup() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let index = fixture.folder.appendingPathComponent("History.plist")
        let original = try fixture.copy("Keep")
        try Library.testCipher.write(History(boards: [.favorites, .favorites]), to: index)
        XCTAssertThrowsError(try Library(folder: fixture.folder))
        XCTAssertEqual(try Clipboard.plainText(fixture.library.payload(for: original.id)), "Keep")
    }

    func testIgnoredWriterStillOwnsItsGracePeriod() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        for pause in [true, false] {
            store.paused = pause
            store.preferences.excludedApps = pause ? [:] : ["example.editor": "Editor"]
            let start = ContinuousClock.now
            fixture.board.clearContents()
            store.capture(sourceName: "Editor", bundleID: "example.editor", now: start)
            XCTAssertTrue(store.copyPending)
            store.capture(source: nil, now: start.advanced(by: .milliseconds(99)))
            XCTAssertTrue(store.copyPending)
            XCTAssertTrue(fixture.board.setString("Skipped", forType: .string))
            store.capture(source: nil, now: start.advanced(by: .milliseconds(100)))
            XCTAssertFalse(store.copyPending)
            XCTAssertTrue(store.history.clips.isEmpty)
        }
    }

    func testTransformedCopyCannotBeReplayedAsItsSource() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let original = try fixture.copy("original")
        XCTAssertTrue(fixture.store.restore(original, transform: .uppercase, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "ORIGINAL")
        let next = try fixture.copy("Next")
        XCTAssertNil(fixture.store.previousClip)
        try fixture.copy("Last")
        XCTAssertEqual(fixture.store.previousClip?.id, next.id)
    }

    func testRecopyRepairsTruncatedPayloadAndPreservesIdentity() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Recovery sample")
        fixture.store.toggle(clip, on: .favorites)
        let file = fixture.folder.appendingPathComponent(clip.storageID.uuidString + ".clip")
        try Data().write(to: file)
        XCTAssertThrowsError(try fixture.library.payload(for: clip.id))
        let repaired = try fixture.copy("Recovery sample")
        XCTAssertEqual(clip.id, repaired.id)
        let reopened = try Library(folder: fixture.folder)
        XCTAssertEqual(reopened.history.clips.count, 1)
        XCTAssertEqual(reopened.history.clips.first?.boards, [Board.favorites.id])
        XCTAssertEqual(try Clipboard.plainText(reopened.payload(for: clip.id)), "Recovery sample")
    }

    func testAmbiguousIdentityRejectsIndexBeforeCleanup() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let first = try fixture.copy("One", concealed: true)
        let second = try fixture.copy("Two")
        let index = fixture.folder.appendingPathComponent("History.plist")
        let orphan = fixture.folder.appendingPathComponent(UUID().uuidString + ".clip")
        for duplicateID in [false, true] {
            var alias = duplicateID ? first : second
            alias.payloadID = duplicateID ? second.storageID : first.storageID
            try Library.testCipher.write(History(clips: [first, alias]), to: index)
            try Data().write(to: orphan)
            XCTAssertThrowsError(try Library(folder: fixture.folder))
            XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
        }
    }

    func testDerivedSecretIsConcealedAndExpiresWithoutChangingSource() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let encoded = Data("Verification code 123456".utf8).base64EncodedString()
        let clip = try fixture.copy(encoded)
        XCTAssertFalse(clip.isPrivate)
        XCTAssertTrue(fixture.store.restore(clip, transform: .decodeBase64, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "Verification code 123456")
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        fixture.store.lockPrivateClips()
        XCTAssertNil(fixture.board.string(forType: .string))
        XCTAssertEqual(try Clipboard.plainText(fixture.library.payload(for: clip.id)), encoded)
    }

    func testCancelledRestoreDoesNotPublishOrReorder() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Queued")
        let current = try fixture.copy("Current")
        let revision = fixture.board.changeCount
        XCTAssertFalse(fixture.store.restore(clip, canPublish: { false }, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.changeCount, revision)
        XCTAssertEqual(fixture.store.history.clips.first?.id, current.id)
        XCTAssertEqual(fixture.store.previousClip?.id, clip.id)
    }

    func testStalePublisherAndExpiryCannotClaimANewerCopy() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let board = fixture.board
        let old = board.clearContents()
        try fixture.copy("Foreign")
        let payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("Private".utf8)]])
        XCTAssertNil(Clipboard.publish(payload, to: board, concealed: true, replacing: old))
        let expiry = ClipboardExpiry(board: board)
        expiry.arm(sourceID: UUID(), revision: old, seconds: 60)
        expiry.clear()
        XCTAssertEqual(board.string(forType: .string), "Foreign")
    }

    func testFailedIndexCommitAndInterruptedCleanupPreserveLastSnapshot() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Committed")
        let index = fixture.folder.appendingPathComponent("History.plist")
        let saved = try Data(contentsOf: index)
        let file = FileManager.default
        try file.removeItem(at: index)
        try file.createDirectory(at: index, withIntermediateDirectories: false)
        let replacement = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("Committed ".utf8)]])
        XCTAssertThrowsError(try fixture.library.record(replacement, source: "Editor"))
        XCTAssertEqual(fixture.library.history.clips, [clip])
        XCTAssertEqual(try file.contentsOfDirectory(atPath: fixture.folder.path).count, 2)
        try file.removeItem(at: index)
        try saved.write(to: index)
        let orphan = fixture.folder.appendingPathComponent(UUID().uuidString + ".clip")
        try Library.testCipher.write(replacement, to: orphan)
        let reopened = try Library(folder: fixture.folder)
        XCTAssertEqual(reopened.history.clips, [clip])
        XCTAssertEqual(try Clipboard.plainText(reopened.payload(for: clip.id)), "Committed")
        XCTAssertFalse(file.fileExists(atPath: orphan.path))
    }

    func testRestartModelForEquivalentCopiesPrivacyAndRetention() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        var library = fixture.library
        try library.update { $0.unpinnedLimit = 3 }
        struct Entry {
            let key: Int
            let id: UUID
            let hidden: Bool
        }
        var model: [Entry] = []
        for step in 0..<64 {
            let key = [0, 1, 0, 2, 3, 3, 1, 4][step % 8]
            let marker = "Model specimen \(key)"
            let text = marker + (step.isMultiple(of: 3) ? "\n" : "")
            let concealed = step.isMultiple(of: 5)
            let allowed = !step.isMultiple(of: 7)
            let old = model.first { $0.key == key }
            let hidden = concealed || old?.hidden == true
            let payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]], concealed: concealed)
            let result = try library.record(payload, source: "Editor", includePrivate: allowed)
            if hidden && !allowed {
                XCTAssertNil(result)
            } else {
                let id = try XCTUnwrap(result?.id)
                if let old { XCTAssertEqual(id, old.id) }
                model.removeAll { $0.key == key }
                model.insert(Entry(key: key, id: id, hidden: hidden), at: 0)
                if model.count > 3 { model.removeLast() }
            }
            library = try Library(folder: fixture.folder)
            let clips = library.history.clips
            XCTAssertEqual(clips.map(\.id), model.map(\.id))
            XCTAssertEqual(clips.map(\.isPrivate), model.map(\.hidden))
            for (clip, expected) in zip(clips, model) {
                if expected.hidden {
                    XCTAssertThrowsError(try library.payload(for: clip.id))
                    XCTAssertFalse(clip.matches("specimen"))
                } else {
                    let value = try Clipboard.plainText(library.payload(for: clip.id))
                    XCTAssertEqual(value?.trimmingCharacters(in: .newlines), "Model specimen \(expected.key)")
                }
            }
            let files = try FileManager.default.contentsOfDirectory(at: fixture.folder, includingPropertiesForKeys: nil)
            XCTAssertEqual(files.count, model.count + 1)
            for file in files {
                let data = try Data(contentsOf: file)
                XCTAssertTrue(HistoryCipher.isSealed(data))
                XCTAssertNil(data.range(of: Data("Model specimen".utf8)))
            }
        }
    }

    func testTrimmedPreviewCannotRemainAsAPrivateTitleOrSearchTerm() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("  Orchard  \nDetails")
        fixture.store.change { $0.clips[0].rename(to: "Orchard") }
        fixture.store.enqueueInStack(clip)
        fixture.store.protect(clip)
        XCTAssertEqual(fixture.store.nextStackEntry?.clip.listTitle, PrivateKind.other.title)
        fixture.store.query = "Orchard"
        XCTAssertTrue(fixture.store.visible.isEmpty)
        XCTAssertNil(try Library(folder: fixture.folder).history.clips.first?.customName)
    }

    func testOrphanCleanupDoesNotRecursivelyRemoveDirectories() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let directory = fixture.folder.appendingPathComponent(UUID().uuidString + ".clip", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let sentinel = directory.appendingPathComponent("Keep")
        try Data([1]).write(to: sentinel)
        _ = try Library(folder: fixture.folder)
        XCTAssertEqual(try Data(contentsOf: sentinel), Data([1]))
    }

    func testOnlyStackOrderSurvivesRestart() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        fixture.store.toggleStackOrder()
        fixture.store.startStackRecording()
        try fixture.copy("Queued", concealed: true)
        XCTAssertEqual(fixture.store.stackEntries.count, 1)
        let reopened = ShelfStore(library: try Library(folder: fixture.folder), pasteboard: fixture.board, defaults: fixture.defaults)
        XCTAssertEqual(reopened.pasteStack.order, .lifo)
        XCTAssertFalse(reopened.pasteStack.isActive)
        XCTAssertTrue(reopened.stackEntries.isEmpty)
        XCTAssertNil(reopened.previousClip)
        XCTAssertTrue(reopened.selected?.isPrivate == true)
    }
}
