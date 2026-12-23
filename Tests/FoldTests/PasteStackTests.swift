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

        let e1 = stack.enqueue(a)
        let e2 = stack.enqueue(b)
        let e3 = stack.enqueue(c)
        let e4 = stack.enqueue(a)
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
        XCTAssertEqual(stack.popNext(), e1)
        XCTAssertTrue(stack.isRecording)
        XCTAssertEqual(stack.popNext(), e2)
        XCTAssertTrue(stack.entries.isEmpty)
        XCTAssertFalse(stack.isRecording)
        XCTAssertFalse(stack.isActive)

        stack.isRecording = true
        let single = stack.enqueue(a)
        XCTAssertEqual(stack.remove(entryID: single.id), single)
        XCTAssertTrue(stack.isRecording, "removing a mistaken entry keeps recording active")
        stack.clear()
        XCTAssertFalse(stack.isRecording)

        var ids: [UUID] = []
        for _ in 0..<(PasteStack.maxEntries + 5) {
            let id = UUID()
            ids.append(id)
            stack.enqueue(id)
        }
        XCTAssertEqual(stack.count, PasteStack.maxEntries)
        XCTAssertEqual(stack.entries.first?.clipID, ids[5])
        XCTAssertEqual(stack.entries.last?.clipID, ids.last)
    }

    func testPreferencesDecodeLegacyPlistAndPersistStackShortcutRemoval() throws {
        let suite = "local.fold.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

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

        let legacyData = try PropertyListEncoder().encode(LegacyPreferences())
        defaults.set(legacyData, forKey: "shelfPreferences.v1")
        let upgraded = ShelfPreferences.load(from: defaults)
        XCTAssertEqual(upgraded.includePrivate, false)
        XCTAssertEqual(upgraded.retentionDays, 7)
        XCTAssertEqual(upgraded.excludedApps, ["com.example.vault": "Vault"])
        XCTAssertEqual(upgraded.compact, true)
        XCTAssertEqual(upgraded.stackShortcut, .stack)
        XCTAssertEqual(upgraded.stackOrder, .fifo)

        let conflictingLegacy = try PropertyListEncoder().encode(LegacyPreferences(previousShortcut: .stack))
        defaults.set(conflictingLegacy, forKey: "shelfPreferences.v1")
        let upgradedConflict = ShelfPreferences.load(from: defaults)
        XCTAssertEqual(upgradedConflict.previousShortcut, .stack)
        XCTAssertNil(upgradedConflict.stackShortcut)

        var edited = ShelfPreferences()
        edited.stackShortcut = nil
        edited.stackOrder = .lifo
        edited.save(to: defaults)
        let reloadedRemoved = ShelfPreferences.load(from: defaults)
        XCTAssertNil(reloadedRemoved.stackShortcut)
        XCTAssertEqual(reloadedRemoved.stackOrder, .lifo)

        let custom = GlobalShortcut(code: UInt16(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey), key: "S")
        edited.stackShortcut = custom
        edited.save(to: defaults)
        let reloadedCustom = ShelfPreferences.load(from: defaults)
        XCTAssertEqual(reloadedCustom.stackShortcut, custom)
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
        _ = try fixture.copy("Password skipped", concealed: true)
        XCTAssertTrue(store.stackEntries.isEmpty)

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

    func testShelfShortcutCommandSQueuesSelectedClipAndGuardsEditing() {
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
        XCTAssertNil(match("s", editing: true))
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
                PasteStackView(store: store, canPaste: { true }, frameStore: emptyFrames)
                    .padding(12)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: emptySize,
                scheme: scheme
            )
            XCTAssertNotNil(emptyFrames.frames["stack.empty"], "\(scheme)")
            XCTAssertNotNil(emptyFrames.frames["stack.title"], "\(scheme)")
            try emptyShot.write(to: folder.appendingPathComponent("paste-stack-recording-\(tag).png"))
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
                PasteStackView(store: store, canPaste: { true }, frameStore: stackFrames)
                    .padding(12)
                    .background(scheme == .dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : Color(red: 0.895, green: 0.91, blue: 0.935)),
                size: stackSize,
                scheme: scheme
            )
            let title = try XCTUnwrap(stackFrames.frames["stack.title"], "\(scheme)")
            let paste = try XCTUnwrap(stackFrames.frames["stack.paste"], "\(scheme)")
            let list = try XCTUnwrap(stackFrames.frames["stack.list"], "\(scheme)")
            let order = try XCTUnwrap(stackFrames.frames["stack.order"], "\(scheme)")
            XCTAssertGreaterThan(title.width, 50, "\(scheme)")
            XCTAssertLessThanOrEqual(paste.maxX, PasteStackChrome.width - 8, "\(scheme)")
            XCTAssertGreaterThan(list.height, 100, "\(scheme)")
            XCTAssertGreaterThan(order.width, 32, "\(scheme)")
            try stackShot.write(to: folder.appendingPathComponent("paste-stack-\(tag).png"))

            let shelfFrames = FrameStore()
            store.selection = text.id
            let shelfSize = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
            let shelfShot = try renderPNG(
                HistorySplitView(store: store, canPaste: { true }, frameStore: shelfFrames)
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
        window.appearance = appearance
        window.backgroundColor = .clear
        window.isOpaque = false
        let controller = NSHostingController(rootView: view.environment(\.colorScheme, scheme))
        controller.sizingOptions = []
        controller.view.frame = NSRect(origin: .zero, size: size)
        window.contentViewController = controller
        window.setFrame(NSRect(x: -4_000, y: -4_000, width: size.width, height: size.height), display: true)
        window.orderFrontRegardless()
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        controller.view.layoutSubtreeIfNeeded()
        let root = try XCTUnwrap(window.contentView)
        let rep = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}
