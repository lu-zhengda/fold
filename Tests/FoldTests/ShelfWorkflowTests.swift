import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Fold

@MainActor
final class ShelfWorkflowTests: XCTestCase {
    func testFuzzySearchFindsOverlappingStartsWithinTheGapLimit() throws {
        let text = "a---a-b-c"
        let range = try XCTUnwrap(ClipQuery.nearbyRange("abc", in: text))
        XCTAssertEqual(String(text[range]), "a-b-c")
        XCTAssertNil(ClipQuery.nearbyRange("abc", in: "a----b-c"))
        XCTAssertNil(ClipQuery.nearbyRange("abc", in: "a-b\0c"))
        XCTAssertNil(ClipQuery.nearbyRange("abc", in: String(repeating: "-", count: 480) + "a-b-c"))
    }

    func testRemovingPreviewTargetRestoresNormalKeyboardHandling() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let clip = try fixture.copy("Preview")
        store.togglePreview(for: clip)
        store.actionMenuOpen = true
        store.delete(clip)
        XCTAssertNil(store.previewID)
        XCTAssertFalse(store.actionMenuOpen)
        store.undoDelete()
        XCTAssertNil(store.previewID)
        store.togglePreview(for: clip)
        let other = try fixture.copy("Other")
        store.selection = other.id
        XCTAssertNil(store.previewID)
    }

    func testStaleBoardActionCannotCreateAnInvisiblePin() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let clip = try fixture.copy("Draft")
        XCTAssertTrue(store.createBoard(named: "Work"))
        let board = try XCTUnwrap(store.history.boards.last)
        store.removeBoard(board.id)
        store.toggle(clip, on: board)
        XCTAssertEqual(store.unpinnedCount, 1)
        store.clearUnpinned()
        XCTAssertTrue(store.history.clips.isEmpty)
    }

    func testStaleDeletionCannotReplaceAnExistingUndo() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let clip = try fixture.copy("Old")
        let newer = try fixture.copy("Later")
        store.delete(clip)
        store.delete(newer)
        store.delete(clip)
        store.undoDelete()
        XCTAssertEqual(store.selected?.id, newer.id)
    }

    func testQueriesRankExactThenCrossFieldThenFuzzyAndNeverLeakACachedSecret() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let exact = try fixture.copy("Design review")
        let split = try fixture.copy("Review checklists")
        let fuzzy = try fixture.copy("Desiign revview")
        store.change { state in
            state.clips[1].source = "Design"
        }
        store.query = "design review"
        XCTAssertEqual(store.visible.map(\.id), [exact.id, split.id, fuzzy.id])
        store.query = "type:text app:design review"
        XCTAssertEqual(store.visible.map(\.id), [split.id])
        store.query = "type:txet"
        XCTAssertTrue(store.visible.isEmpty)
        store.query = "desgn"
        XCTAssertTrue(store.visible.contains { $0.id == exact.id })
        store.protect(exact)
        XCTAssertFalse(store.visible.contains { $0.id == exact.id })
        store.query = "type:private review"
        XCTAssertTrue(store.visible.isEmpty)
        store.change { $0.clips[2].rename(to: "Trip checklist") }
        store.query = "trip type:private"
        XCTAssertEqual(store.selected?.id, exact.id)
        store.change { $0.clips[2].rename(to: "Picnic") }
        XCTAssertTrue(store.visible.isEmpty)
        store.query = ""
        XCTAssertEqual(store.visible.map(\.id), [fuzzy.id, split.id, exact.id])
    }

    func testIssueTitlesDisambiguateDuplicatesAndBoardSearchKeepsItsQuery() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let original = "https://github.com/example/atlas/issues/241?view=compact"
        let issue = try fixture.copy(original)
        store.change { $0.clips[0].source = "Safari" }
        XCTAssertEqual(issue.listTitle, "atlas · Issue #241")
        XCTAssertFalse(issue.rowDescription(for: ClipQuery("view"), repeated: false).contains("compact"))
        XCTAssertEqual(Clipboard.plainText(try fixture.library.payload(for: issue.id)), original)
        _ = try fixture.copy("Agenda\nFirst draft")
        let other = try fixture.copy("Agenda\nFinal review")
        XCTAssertTrue(store.repeatedTitles.contains(other.listTitle))
        XCTAssertEqual(other.rowDescription(for: ClipQuery(""), repeated: true), "Final review")
        store.query = "safari 241"
        XCTAssertEqual(store.visible.map(\.id), [issue.id])
        store.boardID = Board.favorites.id
        XCTAssertTrue(store.visible.isEmpty)
        XCTAssertEqual(store.elsewhereCount, 1)
        XCTAssertEqual(store.query, "safari 241")
        store.selectBoard(number: 1)
        XCTAssertEqual(store.selected?.id, issue.id)
        store.query = "type:url app:Safari 241"
        XCTAssertEqual(store.selected?.id, issue.id)
        store.query = "app:Notes 241"
        XCTAssertTrue(store.visible.isEmpty)
        let source = "Design-review 241"
        let styled = ClipQuery("review 241").highlighted(source, onAccent: true)
        XCTAssertEqual(String(styled.characters), source)
        XCTAssertEqual(styled.runs.filter { $0.backgroundColor != nil }.count, 2)
    }

    func testClearScopeKeepsPinsNewerCopiesAndCopiesMadeDuringConfirmation() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let deleted = try fixture.copy("One")
        let pinned = try fixture.copy("Two")
        let copiedAgain = try fixture.copy("Three")
        let secret = try fixture.copy("Four", concealed: true)
        XCTAssertTrue(store.canClearFromShelf)
        store.query = "One"
        XCTAssertFalse(store.canClearFromShelf)
        store.query = ""
        store.boardID = Board.favorites.id
        XCTAssertFalse(store.canClearFromShelf)
        store.boardID = nil
        let scope = ClearScope(store.history)
        XCTAssertEqual(scope.count, 4)
        store.add(pinned.id, to: .favorites)
        _ = try fixture.copy("Three")
        let recent = try fixture.copy("Five")
        store.clearUnpinned(scope)
        let reopened = try Library(folder: fixture.folder)
        XCTAssertEqual(reopened.history.clips.map(\.id), [recent.id, copiedAgain.id, pinned.id])
        XCTAssertThrowsError(try reopened.payload(for: deleted.id))
        XCTAssertThrowsError(try reopened.payload(for: secret.id))
        XCTAssertNil(store.undoItem)
    }

    func testPrivateDeleteUndoSurvivesBoardRemovalAndDoesNotLeaveAPurgeSnapshot() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("One", concealed: true)
        let second = try fixture.copy("Two")
        XCTAssertTrue(store.createBoard(named: "Personal"))
        let board = try XCTUnwrap(store.history.boards.last)
        store.add([first.id, second.id], to: board)
        store.add(first.id, to: board)
        XCTAssertEqual(store.visible.count, 2)
        store.delete(first)
        XCTAssertEqual(store.visible.count, 1)
        let file = fixture.folder.appendingPathComponent(first.storageID.uuidString + ".clip")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        store.removeBoard(board.id)
        store.undoDelete()
        XCTAssertEqual(store.selected?.id, first.id)
        XCTAssertTrue(store.selected?.boards.isEmpty == true)
        XCTAssertTrue(store.selected?.isPrivate == true)
        XCTAssertThrowsError(try fixture.library.payload(for: first.id))
        let grant = await store.authorize(first, reason: "Test")
        XCTAssertEqual(Clipboard.plainText(try fixture.library.payload(for: first.id, grant: grant)), "One")
        store.delete(first)
        store.clearUnpinned()
        store.undoDelete()
        XCTAssertTrue(store.history.clips.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testUndoAfterRecopyKeepsNewContentAndRestoresPinsAndProtection() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let original = try fixture.copy("Manual example")
        store.add(original.id, to: .favorites)
        store.change { $0.clips[0].rename(to: "Personal") }
        store.protect(original)
        store.delete(original)
        let replacement = try fixture.copy("Manual example\n")
        store.undoDelete()
        XCTAssertEqual(store.history.clips.map(\.id), [replacement.id])
        XCTAssertEqual(store.selection, replacement.id)
        XCTAssertEqual(store.selected?.customName, "Personal")
        XCTAssertEqual(store.selected?.boards, [Board.favorites.id])
        XCTAssertTrue(store.selected?.isPrivate == true)
        XCTAssertThrowsError(try fixture.library.payload(for: replacement.id))
        store.query = "Manual"
        XCTAssertTrue(store.visible.isEmpty)
    }

    func testUndoDoesNotLeaveAnOrphanWhenNewerCopiesFillHistory() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.change { $0.unpinnedLimit = 1 }
        let original = try fixture.copy("Older")
        store.delete(original)
        let recent = try fixture.copy("Newer")
        store.undoDelete()
        XCTAssertNil(store.undoItem)
        XCTAssertNotNil(store.notice)
        XCTAssertEqual(store.history.clips.map(\.id), [recent.id])
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path)
        XCTAssertEqual(names.filter { $0.hasSuffix(".clip") }, [recent.storageID.uuidString + ".clip"])
    }

    func testClearLeavesPinnedPrivateRestoreAndPendingClipboardRevisionAlone() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let clip = try fixture.copy("Personal sample", concealed: true)
        store.add(clip.id, to: .favorites)
        try fixture.copy("Unpinned")
        let scope = ClearScope(store.history)
        let grant = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: grant, authorizeFile: { _ in nil }))
        store.clearUnpinned(scope)
        XCTAssertEqual(fixture.board.string(forType: .string), "Personal sample")
        try fixture.copy("Another unpinned clip")
        fixture.board.clearContents()
        fixture.board.setString("Just copied", forType: .string)
        store.clearUnpinned(ClearScope(store.history))
        store.capture(source: nil)
        XCTAssertEqual(store.history.clips.first?.preview, "Just copied")
        XCTAssertEqual(store.history.clips.last?.id, clip.id)
    }

    func testRenameReorderPinAndOpenBoardKeepFavoritesFirst() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(store.createBoard(named: "Work"))
        let first = try XCTUnwrap(store.history.boards.last)
        XCTAssertTrue(store.createBoard(named: "Personal"))
        let second = try XCTUnwrap(store.history.boards.last)
        store.renameBoard(first, to: " personal ")
        store.renameBoard(.favorites, to: "No")
        store.moveBoard(first, by: -1)
        XCTAssertEqual(store.history.boards.map(\.name), ["Favorites", "Work", "Personal"])
        store.renameBoard(first, to: "  Travel  ")
        store.moveBoard(second, by: -1)
        store.selectBoard(number: 3)
        XCTAssertEqual(store.boardID, second.id)
        XCTAssertEqual(try Library(folder: fixture.folder).history.boards.map(\.name), ["Favorites", "Personal", "Travel"])
    }

    func testCompactPreviewAndHiddenClipboardActions() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let secret = try fixture.copy("Private", concealed: true)
        store.preferences.compact = true
        XCTAssertTrue(store.isCompact)
        store.togglePreview(for: secret)
        XCTAssertFalse(store.isCompact)
        XCTAssertNil(store.previewID)
        await store.toggleReveal(secret)
        XCTAssertNotNil(store.revealed)
        store.togglePreview(for: secret)
        XCTAssertNil(store.revealed)
        XCTAssertTrue(store.isCompact)
        store.togglePreview(for: secret)
        await store.toggleReveal(secret)
        store.closeShelf()
        XCTAssertNil(store.revealed)
        XCTAssertTrue(store.isCompact)
        XCTAssertEqual(fixture.auth.requests, 1)
        store.preferences.compact = false
        store.togglePreview(for: secret)
        XCTAssertEqual(store.previewID, secret.id)
        store.closeShelf()
        XCTAssertNil(store.previewID)
    }
}
