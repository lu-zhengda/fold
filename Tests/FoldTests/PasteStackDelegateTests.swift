import AppKit
import Carbon
import XCTest
@testable import Fold

/// Runs the real FoldDelegate against a private pasteboard, a stubbed key press and a made-up front app.
@MainActor
final class PasteStackDelegateTests: XCTestCase {
    func testShelfRefusesUnfinishedCutBeforeFirstPoll() throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.shelf.copy("Selected")
        let revision = rig.board.clearContents()
        try rig.shelfKey(open: false)
        XCTAssertEqual(rig.feedback.messages, ["Clipboard changed. Try again."])
        XCTAssertEqual(rig.board.changeCount, revision)
        XCTAssertTrue(rig.delegate.panel.isVisible)
    }

    func testQuickOpenDoesNotReturnFocusToPasteTarget() throws {
        let rig = try StackRig()
        defer { rig.finish() }
        let link = try XCTUnwrap(URL(string: "https://\(UUID().uuidString)/item"))
        try rig.shelf.copy(link.absoluteString)
        try rig.shelfKey(open: true)
        XCTAssertFalse(rig.delegate.panel.isVisible)
        let file = rig.shelf.folder.appendingPathComponent("Sample.txt")
        try Data([1]).write(to: file)
        XCTAssertTrue(Clipboard.write(FileClips.capture([file]), to: rig.board))
        rig.store.capture(source: nil)
        rig.store.selection = rig.store.history.clips.first?.id
        try rig.shelfKey(open: true)
        XCTAssertFalse(rig.delegate.panel.isVisible)
        XCTAssertEqual(rig.launches.map(\.lastPathComponent), ["item", "Sample.txt"])
        XCTAssertEqual(rig.focusReturns, 0)
    }

    func testStackRechecksSlotAtPublication() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["Queued"])
        try rig.shelf.copy("Current")
        rig.press()
        rig.onFrontCheck = { $0.store.clearStack() }
        await rig.wait("slot removed") { rig.queued.isEmpty }
        XCTAssertEqual(rig.board.string(forType: .string), "Current")
        XCTAssertEqual(rig.attempts, 0)
    }

    func testPreviousRechecksRevisionAtPublication() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.shelf.copy("Earlier")
        try rig.shelf.copy("Current")
        rig.delegate.pastePrevious()
        rig.onFrontCheck = { $0.write("Foreign") }
        await rig.wait("destination checked") { rig.onFrontCheck == nil }
        XCTAssertEqual(rig.board.string(forType: .string), "Foreign")
        XCTAssertEqual(rig.attempts, 0)
    }

    func testPreviousRechecksProtectionBeforePosting() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        let earlier = try rig.shelf.copy("Earlier")
        try rig.shelf.copy("Current")
        rig.delegate.pastePrevious()
        await rig.untilBoardHolds("Earlier")
        rig.store.protect(earlier)
        await rig.wait("delivery decision") { !rig.feedback.messages.isEmpty || rig.attempts > 0 }
        XCTAssertEqual(rig.attempts, 0)
        XCTAssertEqual(rig.feedback.messages, ["Clip changed. Try again."])
    }

    func testNewProtectionBeforeDeliveryStopsThePasteAndKeepsTheSlot() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["First", "Second"])
        let first = try XCTUnwrap(rig.store.nextStackEntry)
        rig.press()
        await rig.untilBoardHolds("First")
        rig.store.protect(first.clip)
        await rig.wait("protection change reported") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.attempts, 0)
        XCTAssertEqual(rig.store.nextStackEntry?.id, first.id)
        XCTAssertTrue(rig.store.nextStackEntry?.clip.isPrivate == true)
    }

    func testForeignWriteDuringAuthenticationStopsHeldPresses() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        let first = try rig.shelf.copy("Private", concealed: true)
        rig.store.enqueueInStack(first)
        try rig.queue(["Next"])
        rig.shelf.auth.onVerify = { [weak rig] in rig?.write("Foreign") }
        rig.press()
        rig.press()
        await rig.wait("change reported") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Clipboard changed. Try again."])
        XCTAssertEqual(rig.board.string(forType: .string), "Foreign")
        XCTAssertEqual(rig.attempts, 0)
        XCTAssertEqual(rig.store.stackEntries.count, 2)
    }

    func testRepeatedPreviousRespectsTheFirstReadersAllowance() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.shelf.copy("Earlier")
        try rig.shelf.copy("Latest")
        rig.readDelayMilliseconds = 150
        rig.afterPost = { $0.delegate.pastePrevious() }
        rig.delegate.pastePrevious()
        await rig.wait("both reads") { rig.pasted.count == 2 }
        XCTAssertEqual(rig.pasted, ["Earlier", "Latest"])
    }

    func testHeldPressCannotConsumeAReplacementQueue() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        rig.trusted = false
        let replacement = try rig.shelf.copy("Replacement")
        let sentinel = try rig.shelf.copy("Explicit")
        try rig.queue(["Original"])
        rig.press()
        rig.store.clearStack()
        rig.store.enqueueInStack(replacement)
        let entry = try XCTUnwrap(rig.store.enqueueInStack(sentinel))
        rig.delegate.pasteFromStack(entryID: entry.id)
        await rig.wait("explicit copy") { rig.board.string(forType: .string) == "Explicit" }
        XCTAssertEqual(rig.queued, ["Replacement"])
        XCTAssertEqual(rig.feedback.messages, ["Copied · 1 left"])
    }

    func testPreviousExplainsManualPasteWhenPostingFails() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.shelf.copy("Previous")
        try rig.shelf.copy("Current")
        rig.postSucceeds = false
        rig.delegate.pastePrevious()
        await rig.wait("attempt to post") { rig.attempts == 1 }
        XCTAssertEqual(rig.board.string(forType: .string), "Previous")
        XCTAssertEqual(rig.feedback.messages, ["Copied. Press ⌘V to paste."])
    }

    func testStackPanelReturnsToVisibleBoundsWithoutResizing() throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["First"])
        let controller = rig.delegate.stackPanel
        func sync() {
            controller.sync(store: rig.store, canPaste: { false }, pasteEntry: { _, _ in }, pasteNext: { _ in })
        }
        sync()
        let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title == "Fold Paste Stack" && $0.frame == controller.panelFrame })
        let bounds = try XCTUnwrap(panel.screen?.visibleFrame)
        panel.setFrameOrigin(NSPoint(x: bounds.maxX - 10, y: bounds.midY))
        sync()
        XCTAssertTrue(NSScreen.screens.contains { $0.visibleFrame.contains(panel.frame) })
    }

    func testPanelFollowsTheStackAndClosesAfterTheLastPaste() async throws {
        let rig = try StackRig(observePanel: true)
        defer { rig.finish() }
        XCTAssertFalse(rig.panelVisible)
        XCTAssertTrue(rig.store.startStackRecording())
        await rig.wait("panel opens when recording starts") { rig.panelVisible }
        XCTAssertFalse(rig.delegate.stackPanel.panelCanBecomeKey)
        try rig.shelf.copy("A")
        try rig.shelf.copy("B")
        let two = PasteStackChrome.panelHeight(entryCount: 2)
        await rig.wait("panel fits both clips") { rig.delegate.stackPanel.panelFrame?.height == two }
        rig.press()
        await rig.wait("first paste") { rig.pasted == ["A"] }
        await rig.wait("panel shows what is left") {
            rig.delegate.stackPanel.panelFrame?.height == PasteStackChrome.panelHeight(entryCount: 1)
        }
        XCTAssertTrue(rig.panelVisible)
        rig.press()
        await rig.wait("second paste") { rig.pasted == ["A", "B"] }
        await rig.wait("panel closes after the last paste") { !rig.panelVisible }
        XCTAssertEqual(rig.feedback.messages, ["Paste Stack complete"])
    }

    func testCloseButtonHidesThePanel() async throws {
        let rig = try StackRig(observePanel: true)
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        await rig.wait("panel opens") { rig.panelVisible }
        rig.store.clearStack()
        await rig.wait("panel closes") { !rig.panelVisible }
    }

    func testQuickPressesPasteEveryClipOnceInOrder() async throws {
        for (interval, readDelay) in [(120, 100), (0, 100), (40, 400)] {
            let rig = try StackRig()
            defer { rig.finish() }
            rig.readDelayMilliseconds = readDelay
            try rig.queue(["A", "B", "C", "D"])
            for _ in 0..<4 {
                rig.press()
                try await Task.sleep(for: .milliseconds(interval))
            }
            await rig.wait("four pastes", seconds: 15) { rig.pasted.count == 4 }
            XCTAssertEqual(rig.pasted, ["A", "B", "C", "D"], "pressed every \(interval) ms, read after \(readDelay) ms")
            XCTAssertEqual(rig.posts, 4)
            XCTAssertTrue(rig.store.stackEntries.isEmpty)
        }
    }

    func testCopyBeforeCommandVKeepsTheClipAndSaysSo() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A", "B"])
        rig.press()
        await rig.untilBoardHolds("A")
        rig.write("Foreign")
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Clipboard changed. Try again."])
        XCTAssertEqual(rig.posts, 0)
        XCTAssertEqual(rig.queued, ["A", "B"])
        XCTAssertEqual(rig.board.string(forType: .string), "Foreign")
        rig.press()
        await rig.wait("retry pastes the same clip") { rig.pasted == ["A"] }
        XCTAssertTrue(rig.store.history.clips.contains { $0.preview == "Foreign" })
        XCTAssertEqual(rig.queued, ["B"])
    }

    func testEntryStaysUntilCommandVIsPosted() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A"])
        rig.postSucceeds = false
        rig.press()
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Couldn’t paste. Try again."])
        XCTAssertEqual(rig.queued, ["A"])
        rig.postSucceeds = true
        rig.press()
        await rig.wait("retry") { rig.pasted == ["A"] }
        XCTAssertTrue(rig.queued.isEmpty)
    }

    func testFullStackRefusesTheNextCopyAndSaysSo() async throws {
        let rig = try StackRig(observePanel: true)
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        for number in 1...50 { try rig.shelf.copy("Clip \(number)") }
        XCTAssertEqual(rig.queued.count, 50)
        let extra = try rig.shelf.copy("Clip 51")
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Paste Stack is full. Clip not added."])
        XCTAssertEqual(rig.queued, (1...50).map { "Clip \($0)" })
        XCTAssertNil(rig.store.enqueueInStack(extra))
        await rig.wait("message for Command-S") { rig.feedback.messages.count == 2 }
        XCTAssertEqual(rig.queued.first, "Clip 1")
    }

    func testTrimmingAQueuedClipShowsAMessage() async throws {
        let rig = try StackRig(observePanel: true)
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        try rig.shelf.copy("Old")
        try rig.shelf.copy("Kept")
        rig.store.change { history in
            for index in history.clips.indices where history.clips[index].preview == "Old" {
                let clip = history.clips[index]
                history.clips[index] = Clip(id: clip.id, digest: clip.digest, matchingDigest: clip.matchingDigest, date: clip.date,
                                            source: clip.source, kind: clip.kind, preview: clip.preview, detail: clip.detail,
                                            size: 256 * 1024 * 1024)
            }
        }
        XCTAssertEqual(rig.queued, ["Old", "Kept"])
        try rig.shelf.copy("New")
        XCTAssertEqual(rig.queued, ["Kept", "New"])
        XCTAssertTrue(rig.store.pasteStack.isRecording)
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["1 queued clip was removed from history."])
    }

    func testMessageStaysInThePanelWhenTrimmingEmptiesTheStack() async throws {
        let rig = try StackRig(observePanel: true)
        defer { rig.finish() }
        try rig.queue(["Old"])
        rig.store.preferences.retentionDays = 1
        rig.store.pruneByAge(now: .now.addingTimeInterval(200_000))
        XCTAssertTrue(rig.queued.isEmpty)
        await rig.wait("message") { rig.feedback.messages == ["1 queued clip was removed from history."] }
        await rig.pause(.milliseconds(50))
        XCTAssertTrue(rig.panelVisible)
        rig.store.clearStack()
        await rig.wait("close button") { !rig.panelVisible }
    }

    func testShortcutLeavesAnUnfinishedCutAlone() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A"])
        let revision = rig.board.clearContents()
        rig.press()
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Clipboard changed. Try again."])
        XCTAssertEqual(rig.board.changeCount, revision)
        XCTAssertEqual(rig.queued, ["A"])
        XCTAssertTrue(rig.board.setString("Cut text", forType: .string))
        rig.store.capture(source: nil)
        XCTAssertEqual(rig.store.history.clips.first?.preview, "Cut text")
        rig.press()
        await rig.wait("paste") { rig.pasted == ["A"] }
    }

    func testRowClickLeavesAnUnfinishedCutAlone() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A"])
        let revision = rig.board.clearContents()
        rig.delegate.pasteFromStack(entryID: try XCTUnwrap(rig.store.nextStackEntry).id)
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.board.changeCount, revision)
        XCTAssertEqual(rig.queued, ["A"])
    }

    func testPressDuringPreviousPasteDoesNotOutliveAnUnfinishedCut() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A", "B"])
        rig.afterRead = { reader in
            let revision = reader.board.clearContents()
            reader.press()
            XCTAssertEqual(reader.feedback.messages.last, "Clipboard changed. Try again.")
            XCTAssertTrue(reader.board.setString("Cut text", forType: .string))
            XCTAssertEqual(reader.board.changeCount, revision)
            reader.store.capture(source: nil)
        }
        rig.press()
        await rig.wait("first paste") { rig.pasted == ["A"] }
        await rig.pause(FoldDelegate.readAllowance + .milliseconds(150))
        XCTAssertEqual(rig.board.string(forType: .string), "Cut text")
        XCTAssertEqual(rig.pasted, ["A"])
        XCTAssertEqual(rig.queued, ["B"])
    }

    func testRefusedAuthenticationKeepsThePrivateClipQueued() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        try rig.shelf.copy("Hidden value", concealed: true)
        try rig.shelf.copy("Open value")
        let revision = rig.board.changeCount
        rig.shelf.auth.allow = false
        rig.press()
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        XCTAssertEqual(rig.feedback.messages, ["Private clip stayed locked."])
        XCTAssertEqual(rig.shelf.auth.requests, 1)
        XCTAssertEqual(rig.board.changeCount, revision)
        XCTAssertEqual(rig.posts, 0)
        XCTAssertEqual(rig.store.stackEntries.count, 2)

        rig.shelf.auth.allow = true
        rig.press()
        await rig.wait("private paste") { rig.pasted == ["Hidden value"] }
        XCTAssertEqual(rig.shelf.auth.requests, 2)
        XCTAssertTrue(rig.board.types?.contains(Clipboard.concealedType) == true)
        XCTAssertEqual(rig.queued, ["Open value"])
    }

    func testPressesHeldDuringRefusedAuthenticationStop() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        try rig.shelf.copy("Hidden value", concealed: true)
        try rig.shelf.copy("Open value")
        rig.shelf.auth.allow = false
        rig.shelf.auth.onVerify = { rig.press() }
        rig.press()
        await rig.wait("message") { !rig.feedback.messages.isEmpty }
        await rig.pause(.milliseconds(700))
        XCTAssertEqual(rig.shelf.auth.requests, 1)
        XCTAssertEqual(rig.posts, 0)
        XCTAssertEqual(rig.store.stackEntries.count, 2)
    }

    func testHeldPressStopsWhenTheAppOrClipboardChanges() async throws {
        for changesApp in [true, false] {
            let rig = try StackRig()
            defer { rig.finish() }
            try rig.queue(["A", "B"])
            rig.afterRead = { reader in
                if changesApp { reader.front = FakeApp(pid: 900_002) } else { reader.write("Foreign") }
            }
            rig.press()
            rig.press()
            await rig.wait("message") { !rig.feedback.messages.isEmpty }
            XCTAssertEqual(rig.feedback.messages.last, changesApp ? "The active app changed. Try again." : "Clipboard changed. Check the last paste.")
            XCTAssertEqual(rig.pasted, ["A"])
            XCTAssertEqual(rig.queued, ["B"])
        }
    }

    func testCutBetweenPastesStaysOutOfTheStackAndTheNextPressStillPastes() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        XCTAssertTrue(rig.store.startStackRecording())
        try rig.shelf.copy("A")
        try rig.shelf.copy("B")
        rig.afterRead = { reader in
            reader.write("Cut text")
            reader.press()
        }
        rig.press()
        await rig.wait("second paste") { rig.pasted == ["A", "B"] }
        XCTAssertTrue(rig.store.history.clips.contains { $0.preview == "Cut text" })
        XCTAssertTrue(rig.queued.isEmpty)
    }

    func testStackWaitsForAnEarlierPasteAndPastePreviousWaitsForTheStack() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.shelf.copy("Previous")
        let queued = try rig.shelf.copy("Queued")
        rig.store.enqueueInStack(queued)
        rig.readDelayMilliseconds = 200
        rig.delegate.pastePrevious()
        await rig.untilBoardHolds("Previous")
        rig.press()
        await rig.untilBoardHolds("Queued")
        let firstPost = try XCTUnwrap(rig.firstPost)
        XCTAssertGreaterThanOrEqual(firstPost.duration(to: .now), FoldDelegate.readAllowance)
        await rig.wait("both pastes") { rig.pasted.count == 2 }
        XCTAssertEqual(rig.pasted, ["Previous", "Queued"])

        await rig.pause(.milliseconds(700))
        rig.store.enqueueInStack(queued)
        rig.afterRead = { $0.delegate.pastePrevious() }
        rig.press()
        await rig.wait("third paste") { rig.pasted.count == 3 }
        XCTAssertEqual(rig.posts, 3)
        XCTAssertEqual(rig.pasted.last, "Queued")
        XCTAssertEqual(rig.feedback.messages.last, "Paste Stack is still pasting. Try again.")
    }

    func testWithoutAccessibilityEachPressCopiesOneClip() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        rig.trusted = false
        try rig.queue(["A", "B"])
        rig.press()
        await rig.wait("first copy") { rig.feedback.messages == ["Copied · 1 left"] }
        XCTAssertEqual(rig.board.string(forType: .string), "A")
        XCTAssertEqual(rig.queued, ["B"])
        rig.press()
        await rig.wait("second copy") { rig.feedback.messages.last == "Copied · Paste Stack complete" }
        XCTAssertEqual(rig.board.string(forType: .string), "B")
        XCTAssertEqual(rig.posts, 0)
    }

    func testAnotherCopyRightAfterCommandVIsReported() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A"])
        rig.readDelayMilliseconds = 200
        rig.afterPost = { $0.write("Foreign") }
        rig.press()
        await rig.wait("message") { rig.feedback.messages.last == "Clipboard changed. Check the last paste." }
        XCTAssertEqual(rig.posts, 1)
        XCTAssertEqual(rig.pasted, ["Foreign"], "Fold cannot stop this one, so it has to say so")
    }

    func testExtraPressesAfterTheLastPasteNeverStartRecording() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        try rig.queue(["A"])
        rig.press()
        rig.press()
        await rig.wait("paste") { rig.pasted == ["A"] }
        await rig.pause(.milliseconds(700))
        rig.press()
        rig.press()
        XCTAssertFalse(rig.store.pasteStack.isRecording)
        XCTAssertEqual(rig.feedback.messages.last, "Paste Stack is empty.")
        try rig.shelf.copy("Later copy")
        XCTAssertTrue(rig.queued.isEmpty)
        XCTAssertEqual(rig.posts, 1)
    }

    func testCommandSQueuesTheSelectedClipWhileSearching() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        let clip = try rig.shelf.copy("Searchable")
        let panel = try XCTUnwrap(rig.delegate.panel)
        panel.setFrame(NSRect(x: -20_000, y: -20_000, width: Metrics.panelWidth, height: Metrics.panelHeight), display: false)
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        rig.store.searchFocusRequest += 1
        await rig.wait("search field has focus") { (panel.firstResponder as? NSTextView)?.isFieldEditor == true }
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: UInt16(kVK_ANSI_S)
        ))
        XCTAssertNil(rig.delegate.handle(event))
        XCTAssertEqual(rig.store.stackEntries.map(\.clip.id), [clip.id])
    }

    func testCommandOWaitsForTheStackToFinishPasting() async throws {
        let rig = try StackRig()
        defer { rig.finish() }
        let file = rig.shelf.folder.appendingPathComponent("missing.txt")
        try Data("a".utf8).write(to: file)
        XCTAssertTrue(Clipboard.write(FileClips.capture([file]), to: rig.board))
        rig.store.capture(source: nil)
        try FileManager.default.removeItem(at: file)
        let files = try XCTUnwrap(rig.store.history.clips.first { $0.kind == .files })
        try rig.queue(["A"])
        rig.press()
        await rig.wait("Command-V") { rig.posts == 1 }
        let panel = try XCTUnwrap(rig.delegate.panel)
        panel.setFrame(NSRect(x: -20_000, y: -20_000, width: Metrics.panelWidth, height: Metrics.panelHeight), display: false)
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        rig.store.selection = files.id
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "o", charactersIgnoringModifiers: "o", isARepeat: false, keyCode: UInt16(kVK_ANSI_O)
        ))
        XCTAssertNil(rig.delegate.handle(event))
        XCTAssertEqual(rig.feedback.messages.last, "Paste Stack is still pasting. Try again.")
        XCTAssertTrue(panel.isVisible)
        await rig.wait("paste finishes untouched") { rig.pasted == ["A"] }
        await rig.pause(.milliseconds(700))
        XCTAssertNil(rig.delegate.handle(event))
        XCTAssertEqual(rig.store.notice, "The original file is unavailable.")
    }
}

private final class FakeApp: NSRunningApplication, @unchecked Sendable {
    private let pid: pid_t
    init(pid: pid_t) { self.pid = pid; super.init() }
    override var processIdentifier: pid_t { pid }
    override var isTerminated: Bool { false }
    override var localizedName: String? { "Sample App" }
    override var bundleIdentifier: String? { "example.sample-app" }
    override var hash: Int { Int(pid) }
    override func isEqual(_ object: Any?) -> Bool { (object as? FakeApp)?.pid == pid }
}

@MainActor
private final class RecordedFeedback: ClipboardFeedback {
    private(set) var messages: [String] = []
    override func show(_ message: String) { messages.append(message) }
}

/// The app reads the pasteboard some time after Command-V, like a slow real one.
@MainActor
private final class StackRig {
    let shelf: SampleShelf
    let feedback = RecordedFeedback()
    private(set) var delegate: FoldDelegate!
    var front = FakeApp(pid: 900_001)
    var postSucceeds = true
    var trusted = true
    var onFrontCheck: ((StackRig) -> Void)?
    var launches: [URL] = []
    var focusReturns = 0
    var readDelayMilliseconds = 20
    var afterPost: ((StackRig) -> Void)?
    var afterRead: ((StackRig) -> Void)?
    private(set) var attempts = 0
    private(set) var posts = 0
    private(set) var firstPost: ContinuousClock.Instant?
    private(set) var pasted: [String] = []

    var store: ShelfStore { shelf.store }
    var board: NSPasteboard { shelf.board }
    var panelVisible: Bool { delegate.stackPanel.isVisible }
    var queued: [String] { store.stackEntries.map(\.clip.preview) }

    init(observePanel: Bool = false) throws {
        _ = NSApplication.shared
        shelf = try SampleShelf()
        delegate = FoldDelegate(store: shelf.store, system: PasteSystem(
            frontmostApp: { [weak self] in
                guard let self else { return nil }
                let check = onFrontCheck
                onFrontCheck = nil
                check?(self)
                return front
            },
            isTrusted: { [weak self] in self?.trusted ?? false },
            postPaste: { [weak self] _ in self?.receivePaste() ?? false },
            openLink: { [weak self] in self?.launches.append($0) },
            revealFiles: { [weak self] in self?.launches.append(contentsOf: $0) },
            returnFocus: { [weak self] _ in self?.focusReturns += 1 }
        ), feedback: feedback)
        delegate.installPanel()
        if observePanel { delegate.observeStack() }
    }

    private func receivePaste() -> Bool {
        attempts += 1
        guard postSucceeds else { return false }
        if posts == 0 { firstPost = .now }
        posts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(readDelayMilliseconds)) { [self] in
            pasted.append(board.string(forType: .string) ?? "")
            afterRead?(self)
            afterRead = nil
        }
        afterPost?(self)
        afterPost = nil
        return true
    }

    func shelfKey(open: Bool) throws {
        let panel = try XCTUnwrap(delegate.panel)
        panel.setFrame(NSRect(x: -20_000, y: -20_000, width: Metrics.panelWidth, height: Metrics.panelHeight), display: false)
        panel.orderBack(nil)
        let key = open ? "o" : "\r"
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: open ? .command : [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(open ? kVK_ANSI_O : kVK_Return)
        ))
        XCTAssertNil(delegate.handle(event))
    }

    func press() { delegate.handleStackShortcut() }

    func queue(_ texts: [String]) throws {
        for text in texts { store.enqueueInStack(try shelf.copy(text)) }
    }

    func write(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
    }

    func untilBoardHolds(_ text: String) async {
        await wait("pasteboard holds \(text)") { board.string(forType: .string) == text }
    }

    func pause(_ duration: Duration) async { try? await Task.sleep(for: duration) }

    func wait(_ what: String, seconds: Int = 10, line: UInt = #line, until condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
        XCTAssertTrue(condition(), what, line: line)
    }

    func finish() {
        delegate.panel?.orderOut(nil)
        delegate.stackPanel.hide()
        shelf.finish()
    }
}
