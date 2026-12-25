import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Fold

@MainActor
final class PasteStackTests: XCTestCase {
    func testPasteStackFIFOAndLIFOOrderingMoveRemoveConsumeAndCap() throws {
        var stack = PasteStack()
        XCTAssertFalse(stack.isActive)
        XCTAssertEqual(stack.count, 0)
        XCTAssertNil(stack.nextEntry)

        let a = UUID()
        let b = UUID()
        let c = UUID()
        stack.isRecording = true
        XCTAssertTrue(stack.isActive)

        let e1 = try XCTUnwrap(stack.enqueue(a))
        let e2 = try XCTUnwrap(stack.enqueue(b))
        let e3 = try XCTUnwrap(stack.enqueue(c))
        let e4 = try XCTUnwrap(stack.enqueue(a))
        XCTAssertEqual(stack.orderedEntries, [e1, e2, e3, e4])
        XCTAssertEqual(stack.nextEntry, e1)
        XCTAssertEqual(stack.nextPosition(of: a), 1)
        XCTAssertEqual(stack.nextPosition(of: b), 2)
        XCTAssertEqual(stack.nextPosition(of: c), 3)

        stack.move(entryID: e2.id, by: -1)
        XCTAssertEqual(stack.orderedEntries, [e2, e1, e3, e4])
        XCTAssertEqual(stack.nextEntry, e2)

        stack.toggleOrder()
        XCTAssertEqual(stack.order, .lifo)
        XCTAssertEqual(stack.orderedEntries, [e4, e3, e1, e2])
        XCTAssertEqual(stack.nextEntry, e4)
        XCTAssertEqual(stack.nextPosition(of: a), 1)
        XCTAssertEqual(stack.nextPosition(of: c), 2)

        stack.move(entryID: e3.id, by: -1)
        XCTAssertEqual(stack.orderedEntries, [e3, e4, e1, e2])
        XCTAssertEqual(stack.nextEntry, e3)

        XCTAssertEqual(stack.remove(entryID: e4.id), e4)
        XCTAssertEqual(stack.orderedEntries, [e3, e1, e2])
        XCTAssertTrue(stack.isRecording)

        XCTAssertEqual(stack.popNext(), e3)
        XCTAssertFalse(stack.isRecording, "pasting disarms recording so mid-sequence copies or cuts do not hijack remaining entries")
        XCTAssertEqual(stack.popNext(), e1)
        XCTAssertEqual(stack.popNext(), e2)
        XCTAssertTrue(stack.entries.isEmpty)
        XCTAssertFalse(stack.isRecording)
        XCTAssertFalse(stack.isActive)

        stack.isRecording = true
        let single = try XCTUnwrap(stack.enqueue(a))
        XCTAssertEqual(stack.remove(entryID: single.id), single)
        XCTAssertTrue(stack.isRecording, "removing a mistaken entry keeps recording active")
        stack.clear()
        XCTAssertFalse(stack.isRecording)

        let ids = (0..<PasteStack.maxEntries).map { _ in UUID() }
        for id in ids { XCTAssertNotNil(stack.enqueue(id)) }
        XCTAssertNil(stack.enqueue(UUID()), "a full stack refuses new entries")
        XCTAssertEqual(stack.entries.map(\.clipID), ids)
        XCTAssertEqual(PasteStackOrder.allCases.map(\.title), ["Oldest First", "Newest First"])
    }

    func testStackShortcutIsOffUntilThePersonTurnsItOn() throws {
        let suite = "local.fold.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func reload(_ saved: some Encodable) throws -> ShelfPreferences {
            defaults.set(try PropertyListEncoder().encode(saved), forKey: "shelfPreferences.v1")
            return ShelfPreferences.load(from: defaults)
        }

        XCTAssertNil(ShelfPreferences().stackShortcut)
        XCTAssertNil(ShelfPreferences.load(from: defaults).stackShortcut, "a new install registers no Paste Stack shortcut")

        struct LegacyPreferences: Encodable {
            var includePrivate = false
            var sessionSeconds = 30
            var clipboardSeconds = 15
            var retentionDays = 7
            var excludedApps = ["com.example.vault": "Vault"]
            var compact = true
            var recognizeText = false
            var shelfShortcut = GlobalShortcut.shelf
            var previousShortcut: GlobalShortcut?
        }
        let upgraded = try reload(LegacyPreferences())
        XCTAssertEqual(upgraded.includePrivate, false)
        XCTAssertEqual(upgraded.retentionDays, 7)
        XCTAssertEqual(upgraded.excludedApps, ["com.example.vault": "Vault"])
        XCTAssertEqual(upgraded.compact, true)
        XCTAssertNil(upgraded.stackShortcut, "upgrading from before Paste Stack adds no shortcut")
        XCTAssertEqual(upgraded.stackOrder, .fifo)

        /// What Fold 3.1.0 wrote once any preference changed.
        struct ShippedPreferences: Encodable {
            var stackShortcut: GlobalShortcut?
            var stackShortcutDisabled = false
        }
        let custom = GlobalShortcut(code: UInt16(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey), key: "S")
        XCTAssertNil(try reload(ShippedPreferences(stackShortcut: .stack)).stackShortcut, "the default 3.1.0 turned on by itself is not a choice")
        XCTAssertNil(try reload(ShippedPreferences(stackShortcutDisabled: true)).stackShortcut)
        XCTAssertEqual(try reload(ShippedPreferences(stackShortcut: custom)).stackShortcut, custom, "a shortcut recorded in 3.1.0 stays")

        var edited = ShelfPreferences()
        XCTAssertTrue(edited.useDefaultStackShortcut())
        edited.stackOrder = .lifo
        let enabled = try reload(edited)
        XCTAssertEqual(enabled.stackShortcut, .stack, "turning it on survives a relaunch")
        XCTAssertEqual(enabled.stackOrder, .lifo)

        edited.stackShortcut = custom
        XCTAssertEqual(try reload(edited).stackShortcut, custom)
        edited.stackShortcut = nil
        XCTAssertNil(try reload(edited).stackShortcut, "turning it off survives a relaunch")

        var taken = ShelfPreferences()
        taken.previousShortcut = GlobalShortcut(code: GlobalShortcut.stack.code, modifiers: GlobalShortcut.stack.modifiers, key: "М")
        XCTAssertFalse(taken.useDefaultStackShortcut(), "the same keys under another label still conflict")
        XCTAssertNil(taken.stackShortcut)
    }

    func testStackEntriesFollowStackAndHistoryChanges() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("First field")
        let second = try fixture.copy("Second field")
        XCTAssertTrue(store.stackEntries.isEmpty)

        store.enqueueInStack(first)
        store.enqueueInStack(second)
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["First field", "Second field"])
        store.toggleStackOrder()
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Second field", "First field"])
        store.moveStackEntry(entryID: try XCTUnwrap(store.nextStackEntry).id, by: 1)
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["First field", "Second field"])

        store.change { history in
            for index in history.clips.indices where history.clips[index].id == first.id { history.clips[index].preview = "Edited field" }
        }
        XCTAssertEqual(store.nextStackEntry?.clip.preview, "Edited field", "a queued clip shows its latest edit")
        store.change { history in history.clips.removeAll { $0.id == first.id } }
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [second.id])
        store.clearStack()
        XCTAssertTrue(store.stackEntries.isEmpty)
    }

    /// The panel reads the queue about a dozen times per render. Before the queue was cached, every read indexed all of history.
    func testReadingStackEntriesDoesNotScanHistory() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let clips = (0..<20_000).map { sampleClip(preview: "Clip \($0)") }
        store.change { $0.clips = clips }
        for clip in clips.suffix(10) { XCTAssertNotNil(store.enqueueInStack(clip)) }

        var read = 0
        let elapsed = ContinuousClock().measure {
            for _ in 0..<1_000 { read += store.stackEntries.count }
        }
        XCTAssertEqual(read, 10_000)
        XCTAssertLessThan(elapsed, .seconds(1), "1,000 reads took seconds when each one scanned 20,000 clips")
    }

    func testRecordingWorkflowFIFOAndLIFODuplicatesAndNoSelfCaptureLoop() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store

        XCTAssertTrue(store.startStackRecording())
        let first = try fixture.copy("First field")
        let second = try fixture.copy("Second field")
        let duplicateFirst = try fixture.copy("First field")
        XCTAssertEqual(first.id, duplicateFirst.id)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [first.id, second.id, first.id])
        XCTAssertEqual(store.stackPosition(for: first), 1)
        XCTAssertEqual(store.stackPosition(for: second), 2)

        for expected in ["First field", "Second field", "First field"] {
            let next = try XCTUnwrap(store.nextStackEntry)
            XCTAssertTrue(store.restore(next.clip, authorizeFile: { _ in nil }))
            store.consumeStackEntry(entryID: next.id)
            XCTAssertEqual(fixture.board.string(forType: .string), expected)
            store.capture(source: nil)
        }
        XCTAssertTrue(store.stackEntries.isEmpty)
        XCTAssertFalse(store.pasteStack.isRecording)
        XCTAssertFalse(store.pasteStack.isActive)

        store.toggleStackOrder()
        XCTAssertEqual(store.pasteStack.order, .lifo)
        XCTAssertEqual(ShelfPreferences.load(from: fixture.defaults).stackOrder, .lifo)
        store.enqueueInStack(first)
        store.enqueueInStack(second)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [second.id, first.id])
    }

    func testStackRespectsExclusionsTransientTypesPauseDeletionAndPrivateAuth() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store

        store.paused = true
        XCTAssertFalse(store.startStackRecording())
        XCTAssertFalse(store.pasteStack.isRecording)
        XCTAssertNotNil(store.notice)

        store.paused = false
        XCTAssertTrue(store.startStackRecording())
        let excludedID = "example.org.secret-vault"
        store.preferences.excludedApps[excludedID] = "Secret Vault"
        fixture.board.clearContents()
        fixture.board.setString("Should never queue", forType: .string)
        store.capture(sourceName: "Secret Vault", bundleID: excludedID)
        XCTAssertTrue(store.stackEntries.isEmpty)

        fixture.board.clearContents()
        let transient = NSPasteboardItem()
        transient.setString("Temporary item", forType: .string)
        transient.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        XCTAssertTrue(fixture.board.writeObjects([transient]))
        store.capture(source: nil)
        XCTAssertTrue(store.stackEntries.isEmpty)

        store.preferences.includePrivate = false
        fixture.board.clearContents()
        let skipped = NSPasteboardItem()
        skipped.setString("Password skipped", forType: .string)
        skipped.setData(Data(), forType: Clipboard.concealedType)
        XCTAssertTrue(fixture.board.writeObjects([skipped]))
        store.capture(source: nil)
        XCTAssertTrue(store.stackEntries.isEmpty)
        XCTAssertTrue(store.history.clips.isEmpty)

        store.preferences.includePrivate = true
        let secret = try fixture.copy("TopSecret123!", concealed: true)
        let normal = try fixture.copy("Public value")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [secret.id, normal.id])
        XCTAssertTrue(store.stackEntries[0].clip.isPrivate)
        XCTAssertNil(store.previewPayload(store.stackEntries[0].clip))

        XCTAssertFalse(store.restore(secret, authorizeFile: { _ in nil }))
        XCTAssertEqual(store.stackEntries.count, 2, "failed auth must not pop queued private clip")

        let grant = await store.authorize(secret, reason: "Paste Stack test")
        XCTAssertNotNil(grant)
        let firstEntry = try XCTUnwrap(store.nextStackEntry)
        XCTAssertTrue(store.restore(firstEntry.clip, grant: grant, authorizeFile: { _ in nil }))
        store.consumeStackEntry(entryID: firstEntry.id)
        XCTAssertEqual(fixture.board.string(forType: .string), "TopSecret123!")
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [normal.id])

        store.paused = true
        XCTAssertFalse(store.pasteStack.isRecording, "pausing capture stops active stack recording")
        store.paused = false

        store.delete(normal)
        XCTAssertTrue(store.stackEntries.isEmpty, "deleting a clip prunes it from Paste Stack")

        let unpinned = try fixture.copy("Will clear")
        let pinned = try fixture.copy("Pinned stays")
        store.add(pinned.id, to: .favorites)
        store.enqueueInStack(unpinned)
        store.enqueueInStack(pinned)
        store.clearUnpinned(ClearScope(store.history))
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [pinned.id])
    }

    func testQuitMidwayPreservesEncryptedHistoryClearsPrivateClipboardAndStartsClean() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(store.startStackRecording())
        store.toggleStackOrder()
        let secret = try fixture.copy("MidwaySecret99!", concealed: true)
        let second = try fixture.copy("Second queued field")
        let third = try fixture.copy("Third queued field")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [third.id, second.id, secret.id])

        let grant = await store.authorize(secret, reason: "Midway paste")
        XCTAssertTrue(store.restore(secret, grant: grant, authorizeFile: { _ in nil }))
        let secretEntry = try XCTUnwrap(store.stackEntries.last?.entry)
        store.consumeStackEntry(entryID: secretEntry.id)
        XCTAssertEqual(fixture.board.string(forType: .string), "MidwaySecret99!")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [third.id, second.id])

        store.lockPrivateClips()
        XCTAssertNil(fixture.board.string(forType: .string), "quitting clears a restored private clipboard")

        let reopenedLibrary = try Library(folder: fixture.folder)
        let relaunched = ShelfStore(library: reopenedLibrary, pasteboard: fixture.board, defaults: fixture.defaults)
        XCTAssertFalse(relaunched.pasteStack.isActive)
        XCTAssertFalse(relaunched.pasteStack.isRecording)
        XCTAssertEqual(relaunched.pasteStack.order, .lifo, "preferred stack order persists across relaunch")
        XCTAssertTrue(relaunched.stackEntries.isEmpty)
        XCTAssertEqual(Set(relaunched.history.clips.map(\.id)), Set([secret.id, second.id, third.id]))
    }

    func testMidSequenceCopyInFIFOAndLIFODoesNotHijackRemainingStack() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store

        XCTAssertTrue(store.startStackRecording())
        let a = try fixture.copy("Field A")
        let b = try fixture.copy("Field B")
        let c = try fixture.copy("Field C")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [a.id, b.id, c.id])

        let first = try XCTUnwrap(store.nextStackEntry)
        XCTAssertTrue(store.restore(first.clip, authorizeFile: { _ in nil }))
        store.consumeStackEntry(entryID: first.id)
        XCTAssertFalse(store.pasteStack.isRecording)

        let midCut = try fixture.copy("Cut placeholder")
        XCTAssertEqual(store.history.clips.first?.id, midCut.id, "mid-sequence copies still land in regular History")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [b.id, c.id], "mid-sequence copy must not hijack FIFO stack")

        for expected in [b.id, c.id] {
            let next = try XCTUnwrap(store.nextStackEntry)
            XCTAssertEqual(next.clip.id, expected)
            XCTAssertTrue(store.restore(next.clip, authorizeFile: { _ in nil }))
            store.consumeStackEntry(entryID: next.id)
        }
        XCTAssertFalse(store.pasteStack.isActive)

        store.toggleStackOrder()
        XCTAssertEqual(store.pasteStack.order, .lifo)
        XCTAssertTrue(store.startStackRecording())
        let x = try fixture.copy("LIFO 1")
        let y = try fixture.copy("LIFO 2")
        let z = try fixture.copy("LIFO 3")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [z.id, y.id, x.id])

        let top = try XCTUnwrap(store.nextStackEntry)
        XCTAssertTrue(store.restore(top.clip, authorizeFile: { _ in nil }))
        store.consumeStackEntry(entryID: top.id)
        _ = try fixture.copy("Midway LIFO noise")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [y.id, x.id], "mid-sequence copy must not jump to the top of a LIFO stack")

        XCTAssertTrue(store.startStackRecording())
        let explicit = try fixture.copy("Explicit extra")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [explicit.id, y.id, x.id])
    }

    func testDelayedWritePendingCopyRespectsRecordingStateAndExclusions() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let start = ContinuousClock.now

        XCTAssertTrue(store.startStackRecording())
        fixture.board.clearContents()
        store.capture(source: nil, now: start)
        XCTAssertTrue(store.stackEntries.isEmpty)
        XCTAssertTrue(fixture.board.setString("Delayed recorded", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(40)))
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Delayed recorded"])

        fixture.board.clearContents()
        store.capture(source: nil, now: start.advanced(by: .milliseconds(200)))
        store.stopStackRecording()
        XCTAssertTrue(fixture.board.setString("Stopped before write", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(240)))
        XCTAssertEqual(store.history.clips.first?.preview, "Stopped before write")
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Delayed recorded"])

        fixture.board.clearContents()
        store.capture(source: nil, now: start.advanced(by: .milliseconds(400)))
        XCTAssertTrue(store.startStackRecording())
        XCTAssertTrue(fixture.board.setString("Started after clear", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(440)))
        XCTAssertEqual(store.history.clips.first?.preview, "Started after clear")
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Delayed recorded"])

        let excluded = "example.org.delayed-vault"
        store.preferences.excludedApps[excluded] = "Delayed Vault"
        fixture.board.clearContents()
        store.capture(sourceName: "Delayed Vault", bundleID: excluded, now: start.advanced(by: .milliseconds(600)))
        XCTAssertTrue(fixture.board.setString("Excluded delayed", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(640)))
        XCTAssertEqual(store.stackEntries.map(\.clip.preview), ["Delayed recorded"])
    }

    func testClearingHistoryWhileStackActiveStopsRecordingWhenEmptiedAndKeepsPinned() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store

        XCTAssertTrue(store.startStackRecording())
        _ = try fixture.copy("Unpinned 1")
        _ = try fixture.copy("Unpinned 2")
        XCTAssertEqual(store.stackEntries.count, 2)

        store.clearUnpinned(ClearScope(store.history))
        XCTAssertTrue(store.stackEntries.isEmpty)
        XCTAssertFalse(store.pasteStack.isRecording, "clearing all queued clips must stop zombie recording")
        XCTAssertFalse(store.pasteStack.isActive)

        _ = try fixture.copy("After clear")
        XCTAssertTrue(store.stackEntries.isEmpty)

        XCTAssertTrue(store.startStackRecording())
        let loose = try fixture.copy("Loose entry")
        let pinned = try fixture.copy("Pinned entry")
        store.add(pinned.id, to: .favorites)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [loose.id, pinned.id])
        store.clearUnpinned(ClearScope(store.history))
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [pinned.id])
        XCTAssertTrue(store.pasteStack.isActive)
    }

    func testVeryLargeClipRejectedAndImageClipRetroactiveOCRProtectionInStack() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(store.startStackRecording())

        let oversized = Data(repeating: 0x41, count: Clipboard.byteLimit + 1_024)
        fixture.board.clearContents()
        let bigItem = NSPasteboardItem()
        bigItem.setData(oversized, forType: .string)
        XCTAssertTrue(fixture.board.writeObjects([bigItem]))
        store.capture(source: nil)
        XCTAssertTrue(store.history.clips.isEmpty)
        XCTAssertTrue(store.stackEntries.isEmpty)

        let imagePayload = try renderTestImage("Invoice 48219")
        XCTAssertTrue(Clipboard.write(imagePayload, to: fixture.board))
        store.capture(source: nil)
        let imageClip = try XCTUnwrap(store.stackEntries.first?.clip)
        XCTAssertEqual(imageClip.kind, .image)
        XCTAssertNotNil(imageClip.thumbnail)
        XCTAssertFalse(imageClip.isPrivate)
        XCTAssertFalse(store.restore(imageClip, plainText: true, authorizeFile: { _ in nil }))
        XCTAssertEqual(store.stackEntries.count, 1)

        store.indexRecognizedText("Verification code 742853", for: imageClip.storageID)
        let protectedEntry = try XCTUnwrap(store.stackEntries.first)
        XCTAssertTrue(protectedEntry.clip.isPrivate)
        XCTAssertEqual(protectedEntry.clip.privateKind, .verificationCode)
        XCTAssertNil(protectedEntry.clip.thumbnail)
        XCTAssertNil(store.previewPayload(protectedEntry.clip))
        XCTAssertFalse(store.restore(protectedEntry.clip, authorizeFile: { _ in nil }))
        XCTAssertEqual(store.stackEntries.count, 1, "retroactively protected image stays queued until authorized")

        let grant = await store.authorize(protectedEntry.clip, reason: "Restore protected image")
        XCTAssertNotNil(grant)
        XCTAssertTrue(store.restore(protectedEntry.clip, grant: grant, authorizeFile: { _ in nil }))
        store.consumeStackEntry(entryID: protectedEntry.id)
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        XCTAssertTrue(store.stackEntries.isEmpty)
    }

    func testEmptyRevisionAndDelayedPublishDoNotEnqueueBogusStackEntries() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(store.startStackRecording())

        fixture.board.clearContents()
        store.capture(source: nil)
        XCTAssertTrue(store.stackEntries.isEmpty)

        let first = try fixture.copy("Alpha")
        fixture.board.clearContents()
        store.capture(source: nil)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [first.id])

        let second = try fixture.copy("Beta")
        let duplicate = try fixture.copy("Alpha")
        XCTAssertEqual(first.id, duplicate.id)
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [first.id, second.id, first.id])
    }

    func testLiveFloatingPanelNonActivatingMultiFieldSequentialPasteAndDismissal() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let controller = PasteStackPanelController()
        defer { controller.hide() }

        func syncPanel() {
            controller.sync(
                store: store,
                canPaste: { true },
                pasteEntry: { _, _ in },
                pasteNext: { _ in }
            )
        }

        let destinationWindow = NSWindow(
            contentRect: NSRect(x: -18_000, y: -18_000, width: 320, height: 180),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        destinationWindow.isReleasedWhenClosed = false
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        destinationWindow.contentView = editor
        defer { destinationWindow.close() }

        XCTAssertFalse(controller.isVisible)
        XCTAssertTrue(store.startStackRecording())
        syncPanel()
        XCTAssertTrue(controller.isVisible)
        XCTAssertFalse(controller.panelCanBecomeKey, "floating Paste Stack panel must stay non-activating")

        let fields = [
            "Ada Lovelace",
            "ada@example.org",
            "Order #48219",
            "https://example.com/invoice/48219"
        ]
        for field in fields {
            _ = try fixture.copy(field)
            syncPanel()
        }
        XCTAssertEqual(store.stackEntries.count, 4)
        let topAnchor = try XCTUnwrap(controller.panelFrame?.maxY)

        var pastedFields: [String] = []
        for expected in fields {
            let next = try XCTUnwrap(store.nextStackEntry)
            XCTAssertTrue(store.restore(next.clip, authorizeFile: { _ in nil }))
            store.consumeStackEntry(entryID: next.id)
            syncPanel()
            let pasted = try XCTUnwrap(fixture.board.string(forType: .string))
            editor.insertText(pasted + "\n", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
            pastedFields.append(pasted)
            if !store.stackEntries.isEmpty {
                XCTAssertTrue(controller.isVisible)
                let currentTop = try XCTUnwrap(controller.panelFrame?.maxY)
                XCTAssertEqual(currentTop, topAnchor, accuracy: 2, "floating header top edge stays anchored while items pop")
            }
            XCTAssertEqual(pasted, expected)
        }

        XCTAssertEqual(pastedFields, fields)
        XCTAssertEqual(editor.string, fields.joined(separator: "\n") + "\n")
        XCTAssertFalse(controller.isVisible, "floating panel hides automatically once the final queued clip is delivered")
        XCTAssertFalse(store.pasteStack.isRecording)
    }

    func testShelfShortcutCommandSQueuesSelectedClipAlsoWhileSearching() {
        func match(_ key: String, editing: Bool = false, previewOpen: Bool = false) -> ShelfShortcut? {
            ShelfShortcuts.match(ShelfKeypress(
                keyCode: UInt16(kVK_ANSI_S),
                characters: key,
                charactersIgnoringModifiers: key,
                modifiers: .command,
                editing: editing,
                queryIsEmpty: true,
                previewOpen: previewOpen
            ))
        }
        XCTAssertEqual(match("s"), .enqueueStack)
        XCTAssertEqual(match("s", editing: true), .enqueueStack)
        XCTAssertNil(match("s", previewOpen: true))
        XCTAssertFalse(ShelfShortcuts.repeats(.enqueueStack))
    }

    func testPasteStackLightAndDarkUIAndShelfBadgesRenderCleanly() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.destinationName = "Notes"

        let text = try fixture.copy("Order #48219")
        let link = try fixture.copy("https://github.com/example/atlas/issues/241")
        let color = try fixture.copy("#0061CC")
        let secret = try fixture.copy("VaultPass99!", concealed: true)
        store.change { state in
            for index in state.clips.indices {
                state.clips[index].source = index == 2 ? "Safari" : "Notes"
                state.clips[index].sourceBundleID = index == 2 ? "com.apple.Safari" : "com.apple.Notes"
                state.clips[index].date.addTimeInterval(-TimeInterval(120 * index))
            }
        }

        XCTAssertEqual(PasteStackChrome.panelHeight(entryCount: 0), 102)
        XCTAssertGreaterThan(PasteStackChrome.panelHeight(entryCount: 4), PasteStackChrome.panelHeight(entryCount: 2))
        XCTAssertEqual(PasteStackChrome.panelHeight(entryCount: 10), PasteStackChrome.panelHeight(entryCount: 20))

        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(".build/verification/fold-previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        XCTAssertTrue(store.startStackRecording())
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .dark ? "dark" : "light"
            let emptyFrames = FrameStore()
            let emptySize = CGSize(width: PasteStackChrome.width + 24, height: PasteStackChrome.panelHeight(entryCount: 0) + 24)
            let emptyShot = try renderPNG(
                PasteStackView(store: store, canPaste: { true }, solid: true, frameStore: emptyFrames)
                    .padding(12)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: emptySize,
                scheme: scheme
            )
            XCTAssertNotNil(emptyFrames.frames["stack.empty"], "\(scheme)")
            XCTAssertNotNil(emptyFrames.frames["stack.title"], "\(scheme)")
            try emptyShot.write(to: folder.appendingPathComponent("paste-stack-empty-\(tag).png"))
        }

        store.enqueueInStack(text)
        store.enqueueInStack(link)
        store.enqueueInStack(color)
        store.enqueueInStack(secret)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .dark ? "dark" : "light"
            let stackFrames = FrameStore()
            let stackHeight = PasteStackChrome.panelHeight(entryCount: store.stackEntries.count)
            let stackSize = CGSize(width: PasteStackChrome.width + 24, height: stackHeight + 24)
            let stackShot = try renderPNG(
                PasteStackView(store: store, canPaste: { true }, solid: true, frameStore: stackFrames)
                    .padding(12)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: stackSize,
                scheme: scheme
            )
            let title = try XCTUnwrap(stackFrames.frames["stack.title"], "\(scheme)")
            let paste = try XCTUnwrap(stackFrames.frames["stack.paste"], "\(scheme)")
            let list = try XCTUnwrap(stackFrames.frames["stack.list"], "\(scheme)")
            let order = try XCTUnwrap(stackFrames.frames["stack.order"], "\(scheme)")
            let expectedTitleWidth = ShelfLabel.measure("Paste Stack", font: ShelfLabel.uiFont(size: 13, emphasized: true))
            XCTAssertGreaterThanOrEqual(title.width, expectedTitleWidth, "Paste Stack title must not truncate (\(scheme))")
            XCTAssertLessThanOrEqual(paste.maxX, PasteStackChrome.width - 8, "\(scheme)")
            XCTAssertGreaterThan(list.height, 100, "\(scheme)")
            XCTAssertGreaterThan(order.width, 32, "\(scheme)")
            try stackShot.write(to: folder.appendingPathComponent("paste-stack-recording-\(tag).png"))

            let shelfFrames = FrameStore()
            store.selection = text.id
            let shelfSize = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
            let shelfShot = try renderPNG(
                HistorySplitView(store: store, canPaste: { true }, solid: true, frameStore: shelfFrames)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: shelfSize,
                scheme: scheme
            )
            let stackButton = try XCTUnwrap(shelfFrames.frames["stack"], "\(scheme)")
            let search = try XCTUnwrap(shelfFrames.frames["search"], "\(scheme)")
            XCTAssertGreaterThanOrEqual(search.width, 130, "\(scheme)")
            XCTAssertLessThan(stackButton.maxX, shelfSize.width, "\(scheme)")
            try shelfShot.write(to: folder.appendingPathComponent("shelf-with-stack-\(tag).png"))
        }

        store.consumeStackEntry(entryID: try XCTUnwrap(store.nextStackEntry).id)
        try renderPanel(store, name: "paste-stack-pasting", to: folder)
        while store.enqueueInStack(link) != nil {}
        try renderPanel(store, name: "paste-stack-message", to: folder)
    }

    private func renderPanel(_ store: ShelfStore, name: String, to folder: URL) throws {
        let height = PasteStackChrome.panelHeight(entryCount: store.stackEntries.count, notice: store.stackNotice != nil)
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try renderPNG(
                PasteStackView(store: store, canPaste: { true }, solid: true)
                    .padding(12)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: CGSize(width: PasteStackChrome.width + 24, height: height + 24),
                scheme: scheme
            )
            try shot.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
        }
    }

    private func renderPNG<V: View>(_ view: V, size: CGSize, scheme: ColorScheme) throws -> Data {
        _ = NSApplication.shared
        let appearance = try XCTUnwrap(NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.appearance = appearance
        window.backgroundColor = .clear
        window.isOpaque = false
        let controller = NSHostingController(rootView: view
            .environment(\.colorScheme, scheme)
            .frame(width: size.width, height: size.height, alignment: .topLeading))
        controller.sizingOptions = []
        controller.view.frame = NSRect(origin: .zero, size: size)
        controller.view.appearance = appearance
        window.contentViewController = controller
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        defer {
            window.contentViewController = nil
            window.close()
        }
        PanelSurface.prepare(window)
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        PanelSurface.prepare(window)
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        let bounds = controller.view.bounds
        let scale: CGFloat = 2
        controller.view.wantsLayer = true
        controller.view.layer?.contentsScale = scale
        window.display()
        controller.view.display(bounds)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(Int((bounds.width * scale).rounded()), 1),
            pixelsHigh: max(Int((bounds.height * scale).rounded()), 1),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = bounds.size
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale)
        controller.view.cacheDisplay(in: bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func renderTestImage(_ text: String) throws -> Payload {
        let label = Text(verbatim: text)
            .font(.system(size: 36, weight: .medium))
            .foregroundStyle(Color.black)
            .padding(24)
            .background(Color.white)
        let renderer = ImageRenderer(content: label)
        renderer.scale = 2
        let data = try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        return Payload(items: [[NSPasteboard.PasteboardType.tiff.rawValue: data]])
    }
}
