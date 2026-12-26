import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Fold

@MainActor
final class CaptureWorkflowTests: XCTestCase {
    func testPendingCopyHonorsInterveningOptOutWithoutAnotherPoll() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        for excludeSource in [false, true] {
            let now = ContinuousClock.now
            fixture.board.clearContents()
            store.capture(sourceName: "Editor", bundleID: "example.editor", now: now)
            XCTAssertTrue(store.copyPending)
            if excludeSource {
                store.preferences.excludedApps["example.editor"] = "Editor"
                store.preferences.excludedApps["example.editor"] = nil
            } else {
                store.preferences.includePrivate = false
                store.preferences.includePrivate = true
            }
            XCTAssertTrue(fixture.board.setString(excludeSource ? "Draft" : "Verification code 463902", forType: .string))
            store.capture(source: nil, now: now.advanced(by: .milliseconds(80)))
            XCTAssertTrue(store.history.clips.isEmpty)
        }
        try fixture.copy("Allowed")
        XCTAssertNil(store.previousClip)
    }

    func testPendingCopyCannotJoinANewRecording() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        for clear in [false, true] {
            let now = ContinuousClock.now
            store.startStackRecording()
            fixture.board.clearContents()
            store.capture(source: nil, now: now)
            if clear { store.clearStack() } else { store.stopStackRecording() }
            store.startStackRecording()
            XCTAssertTrue(fixture.board.setString("Late", forType: .string))
            store.capture(source: nil, now: now.advanced(by: .milliseconds(80)))
            XCTAssertEqual(store.selected?.preview, "Late")
            XCTAssertTrue(store.stackEntries.isEmpty)
        }
        let next = try fixture.copy("Intended")
        XCTAssertEqual(store.stackEntries.map(\.clip.id), [next.id])
    }

    func testVisionAndIndexingRespectVisibilityAndPrivacy() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let sample = try renderImage("Orchard Library")
        XCTAssertTrue(Clipboard.write(sample, to: fixture.board))
        store.capture(source: nil)
        let clip = try XCTUnwrap(store.selected)
        XCTAssertEqual(clip.kind, .image)
        XCTAssertNotNil(clip.thumbnail)
        let recognition = try XCTUnwrap(store.recognitionTask)
        await recognition.value
        let text = try XCTUnwrap(store.selected?.recognizedText)
        XCTAssertTrue(text.localizedCaseInsensitiveContains("Orchard"))
        store.query = "type:image orchard"
        XCTAssertEqual(store.visible.map(\.id), [clip.id])
        store.preferences.recognizeText = false
        XCTAssertTrue(store.visible.isEmpty)
        XCTAssertNil(try Library(folder: fixture.folder).history.clips.first?.recognizedText)
        store.indexRecognizedText("Orchard", for: clip.storageID)
        XCTAssertTrue(store.visible.isEmpty)
        store.preferences.recognizeText = true
        store.indexRecognizedText("Verification code 742853", for: clip.storageID)
        store.query = "type:private"
        let locked = try XCTUnwrap(store.selected)
        XCTAssertEqual(locked.privateKind, .verificationCode)
        XCTAssertNil(locked.thumbnail)
        XCTAssertNil(locked.recognizedText)
        XCTAssertNil(store.previewPayload(clip))
        store.indexRecognizedText("Orchard", for: clip.storageID)
        store.query = "742853"
        XCTAssertTrue(store.visible.isEmpty)
        store.query = "Orchard"
        XCTAssertTrue(store.visible.isEmpty)
    }

    func testAutomaticProtectionSkipsOCRForConfidentialImages() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let payload = try renderImage("Orchard")
        XCTAssertTrue(Clipboard.write(payload, to: fixture.board, concealed: true))
        fixture.store.capture(source: nil)
        let clip = try XCTUnwrap(fixture.store.selected)
        XCTAssertEqual(clip.kind, .image)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertNil(fixture.store.recognitionTask)
        XCTAssertNil(clip.thumbnail)
        XCTAssertNil(clip.recognizedText)
        XCTAssertNil(fixture.store.previewPayload(clip))
    }

    func testPlainTextDropsStylingOnlyOnRestoreAndProtectsPrivateText() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let text = "One line\nA non-breaking example"
        let rtf = try NSAttributedString(string: text).data(from: NSRange(location: 0, length: text.utf16.count), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let styled = Payload(items: [[NSPasteboard.PasteboardType.rtf.rawValue: rtf]])
        XCTAssertTrue(Clipboard.write(styled, to: fixture.board, concealed: true))
        fixture.store.capture(source: nil)
        let clip = try XCTUnwrap(fixture.store.selected)
        XCTAssertFalse(fixture.store.restore(clip, plainText: true, authorizeFile: { _ in nil }))
        let grant = await fixture.store.authorize(clip, reason: "Test")
        XCTAssertTrue(fixture.store.restore(clip, grant: grant, plainText: true, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), text)
        XCTAssertNil(fixture.board.data(forType: .rtf))
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        let nextGrant = await fixture.store.authorize(clip, reason: "Test")
        let saved = try fixture.library.payload(for: clip.id, grant: nextGrant)
        XCTAssertEqual(saved.items.first?[NSPasteboard.PasteboardType.rtf.rawValue], rtf)
    }

    func testRTFDOnlyCopyCanBeDetectedAndRestoredAsPlainText() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let text = "Your verification code is 638725"
        let rich = NSAttributedString(string: text)
        let data = try XCTUnwrap(rich.rtfd(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
        let payload = Payload(items: [[NSPasteboard.PasteboardType.rtfd.rawValue: data]])
        XCTAssertEqual(Clipboard.plainText(payload), text)
        let clip = try XCTUnwrap(fixture.library.record(payload, source: "TextEdit"))
        XCTAssertEqual(clip.privateKind, .verificationCode)
        XCTAssertFalse(clip.matches("638725"))
    }

    func testPreviousClipTracksActualCopiesEvenAfterReordering() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let a = try fixture.copy("First")
        XCTAssertNil(store.previousClip)
        let b = try fixture.copy("Second", concealed: true)
        XCTAssertEqual(store.previousClip?.id, a.id)
        _ = try fixture.copy("Second")
        XCTAssertEqual(store.previousClip?.id, a.id)
        _ = try fixture.copy("Third")
        XCTAssertEqual(store.previousClip?.id, b.id)
        store.toggle(a, on: .favorites)
        store.toggle(a, on: .favorites)
        XCTAssertEqual(store.previousClip?.id, b.id)
        XCTAssertTrue(store.previousClip?.isPrivate == true)
        XCTAssertFalse(store.restore(b, authorizeFile: { _ in nil }))
        fixture.board.clearContents()
        XCTAssertNil(store.previousClip)
        store.capture(source: nil)
        _ = try fixture.copy("Fourth")
        XCTAssertNil(store.previousClip)
        store.paused = true
        store.paused = false
        _ = try fixture.copy("Fifth")
        XCTAssertNil(store.previousClip)
    }

    func testSkippedRevisionMakesPreviousUnknownEvenWhenNewestIsADuplicate() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("First")
        let second = try fixture.copy("Second")
        XCTAssertEqual(store.previousClip?.id, first.id)

        fixture.board.clearContents()
        fixture.board.setString("Unobserved", forType: .string)
        let duplicate = try fixture.copy("Second")
        XCTAssertEqual(duplicate.id, second.id)
        XCTAssertNil(store.previousClip)
        _ = try fixture.copy("Third")
        XCTAssertEqual(store.previousClip?.id, second.id)

        fixture.board.clearContents()
        fixture.board.setString("Another missed copy", forType: .string)
        let newest = try fixture.copy("Fourth")
        XCTAssertNil(store.previousClip)
        XCTAssertEqual(store.history.clips.map(\.preview), ["Fourth", "Third", "Second", "First"])
        _ = try fixture.copy("Fifth")
        XCTAssertEqual(store.previousClip?.id, newest.id)
    }

    func testPastePreviousAndShelfCaptureDoNotConsumePendingCopy() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("First")
        let start = ContinuousClock.now
        fixture.board.clearContents()
        store.capture(sourceName: "Editor", bundleID: "example.editor", now: start)
        XCTAssertNil(store.previousClip)
        store.capture(source: nil, now: start)
        store.capture(source: nil, now: start.advanced(by: .milliseconds(99)))
        let item = NSPasteboardItem()
        item.setString("Confidential fixture", forType: .string)
        item.setData(Data(), forType: Clipboard.concealedType)
        XCTAssertTrue(fixture.board.writeObjects([item]))
        store.capture(sourceName: "Browser", bundleID: "example.browser", now: start.advanced(by: .milliseconds(100)))
        let latest = try XCTUnwrap(store.selected)
        XCTAssertTrue(latest.isPrivate)
        XCTAssertEqual(latest.source, "Editor")
        XCTAssertFalse(latest.matches("Confidential fixture"))
        XCTAssertEqual(store.previousClip?.id, first.id)
    }

    func testEmptyRevisionExpiresAtOriginalDeadlineDespiteExtraCaptures() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let start = ContinuousClock.now
        fixture.board.clearContents()
        store.poll(now: start)
        store.capture(source: nil, now: start.advanced(by: .milliseconds(99)))
        store.poll(now: start.advanced(by: .milliseconds(100)))
        XCTAssertTrue(fixture.board.setString("Too late", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(101)))
        XCTAssertTrue(store.history.clips.isEmpty)
        XCTAssertNil(store.previousClip)
    }

    func testPollCapturesPendingWriteBeforeMaintenanceWithoutAnotherRevision() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("First")
        let start = ContinuousClock.now
        store.poll(now: start)
        let revision = fixture.board.clearContents()
        store.poll(now: start.advanced(by: .milliseconds(100)))
        XCTAssertTrue(fixture.board.setString("Second", forType: .string))
        XCTAssertEqual(fixture.board.changeCount, revision)
        store.poll(now: start.advanced(by: .milliseconds(200)))
        XCTAssertEqual(store.history.clips.map(\.preview), ["Second", "First"])
        XCTAssertEqual(store.previousClip?.id, first.id)
    }

    func testIdlePollRunsMaintenanceEveryHalfSecond() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let start = ContinuousClock.now
        store.poll(now: start)
        for boundary in [500, 1_000] {
            store.pause(for: -1)
            store.poll(now: start.advanced(by: .milliseconds(boundary - 1)))
            XCTAssertTrue(store.paused)
            store.poll(now: start.advanced(by: .milliseconds(boundary)))
            XCTAssertFalse(store.paused)
        }
    }

    func testPendingCopyRemembersPrivateOptOutDuringAnEmptySample() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let start = ContinuousClock.now
        fixture.board.clearContents()
        store.capture(source: nil, now: start)
        store.preferences.includePrivate = false
        store.capture(source: nil, now: start.advanced(by: .milliseconds(50)))
        store.preferences.includePrivate = true
        XCTAssertTrue(fixture.board.setString("Verification code 463902", forType: .string))
        store.capture(source: nil, now: start.advanced(by: .milliseconds(100)))
        XCTAssertTrue(store.history.clips.isEmpty)
    }

    func testPendingCopyCannotCrossPrivacyBoundaries() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let excluded = "example.excluded"
        store.preferences.excludedApps[excluded] = "Excluded"
        fixture.board.clearContents()
        store.capture(sourceName: "Excluded", bundleID: excluded)
        fixture.board.setString("Excluded at clear", forType: .string)
        store.capture(source: nil)

        fixture.board.clearContents()
        store.capture(source: nil)
        fixture.board.setString("Excluded at write", forType: .string)
        store.capture(sourceName: "Excluded", bundleID: excluded)
        store.capture(source: nil)

        fixture.board.clearContents()
        store.capture(source: nil)
        store.paused = true
        fixture.board.setString("Paused", forType: .string)
        store.paused = false
        store.capture(source: nil)

        for initialSetting in [false, true] {
            store.preferences.includePrivate = initialSetting
            fixture.board.clearContents()
            store.capture(source: nil)
            store.preferences.includePrivate.toggle()
            fixture.board.setString("Verification code 463902", forType: .string)
            store.capture(source: nil)
        }
        XCTAssertTrue(store.history.clips.isEmpty)
        _ = try fixture.copy("Next")
        XCTAssertNil(store.previousClip)
    }

    func testCaptureExclusionsTemporaryTypesAndPreferenceOptOut() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let original = try fixture.copy("First")
        let id = "example.org.test-app"
        store.preferences.excludedApps[id] = "Fixture"
        fixture.board.clearContents()
        fixture.board.setString("Excluded", forType: .string)
        store.capture(sourceName: "Fixture", bundleID: id)
        XCTAssertEqual(store.selected?.id, original.id)
        store.preferences.excludedApps[id] = nil
        fixture.board.clearContents()
        fixture.board.setString("Included", forType: .string)
        store.capture(sourceName: "Fixture", bundleID: id)
        XCTAssertNotEqual(store.selected?.id, original.id)
        XCTAssertNil(store.previousClip)
        store.preferences.includePrivate = false
        _ = try fixture.copy("Verification code 463902")
        _ = try fixture.copy("Marker", concealed: true)
        for raw in ["org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
            fixture.board.clearContents()
            let item = NSPasteboardItem()
            item.setString(raw, forType: .string)
            item.setData(Data(), forType: .init(raw))
            XCTAssertTrue(fixture.board.writeObjects([item]))
            store.capture(source: nil)
        }
        XCTAssertEqual(store.history.clips.count, 2)
        store.preferences.includePrivate = true
        let locked = try fixture.copy("Example", concealed: true)
        XCTAssertTrue(locked.isPrivate)
        XCTAssertEqual(store.history.clips.count, 3)
    }

    func testPauseResumesWithoutImportingWhatWasCopiedInTheMeantime() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        _ = try fixture.copy("First")
        store.pause(for: 900)
        _ = try fixture.copy("While paused")
        XCTAssertTrue(store.paused)
        let resumed = ShelfStore(library: fixture.library, pasteboard: fixture.board, defaults: fixture.defaults)
        XCTAssertTrue(resumed.paused)
        XCTAssertNotNil(resumed.resumeDate)
        store.pause(for: -1)
        store.capture(source: nil)
        XCTAssertFalse(store.paused)
        XCTAssertNil(store.resumeDate)
        _ = try fixture.copy("Next")
        XCTAssertEqual(store.history.clips.map(\.preview), ["Next", "First"])
        XCTAssertNil(store.previousClip)
    }

    func testAgeLimitKeepsPinnedWithSameRulesForPrivateClips() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let recent = try fixture.copy("First")
        let pinned = try fixture.copy("Second", concealed: true)
        let old = try fixture.copy("Third", concealed: true)
        store.add(pinned.id, to: .favorites)
        store.change { state in
            state.clips[0].date = Date.now.addingTimeInterval(-200_000)
            state.clips[1].date = Date.now.addingTimeInterval(-200_000)
        }
        let change = RetentionChange.days(1)
        XCTAssertEqual(change.removalCount(in: store), 1)
        change.apply(to: store)
        XCTAssertEqual(store.history.clips.map(\.id), [pinned.id, recent.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.folder.appendingPathComponent(old.storageID.uuidString + ".clip").path))
        store.pruneByAge(now: Date.now.addingTimeInterval(90_000))
        XCTAssertEqual(store.history.clips.map(\.id), [pinned.id])
        XCTAssertTrue(store.selected?.isPrivate == true)
        XCTAssertEqual(ShelfPreferences.load(from: fixture.defaults).retentionDays, 1)
    }

    func testRestoredPrivateClipboardExpiresOnlyIfUnchanged() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.preferences.clipboardSeconds = 1
        store.preferences.sessionSeconds = 0
        let clip = try fixture.copy("Protected", concealed: true)
        let first = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: first, authorizeFile: { _ in nil }))
        try await Task.sleep(for: .milliseconds(1_180))
        XCTAssertNil(fixture.board.string(forType: .string))
        XCTAssertEqual(store.history.clips.count, 1)
        let second = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: second, authorizeFile: { _ in nil }))
        fixture.board.clearContents()
        fixture.board.setString("Later", forType: .string)
        try await Task.sleep(for: .milliseconds(1_180))
        XCTAssertEqual(fixture.board.string(forType: .string), "Later")
        XCTAssertEqual(fixture.auth.requests, 2)
    }

    func testUndoCannotRestoreDisabledImageTextIntoSearchOrDisk() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(Clipboard.write(try renderImage("Sample"), to: fixture.board))
        store.capture(source: nil)
        let image = try XCTUnwrap(store.selected)
        store.indexRecognizedText("Orchard", for: image.storageID)
        XCTAssertEqual(store.selected?.recognizedText, "Orchard")
        store.delete(image)
        store.preferences.recognizeText = false
        store.undoDelete()
        XCTAssertEqual(store.selected?.id, image.id)
        XCTAssertNil(store.selected?.recognizedText)
        XCTAssertNil(try Library(folder: fixture.folder).history.clips.first?.recognizedText)
        store.query = "Orchard"
        XCTAssertTrue(store.visible.isEmpty)
    }

    func testUndoRestartsInterruptedRecognition() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        XCTAssertTrue(Clipboard.write(try renderImage("Orchard Library"), to: fixture.board))
        store.capture(source: nil)
        let clip = try XCTUnwrap(store.selected)
        store.delete(clip)
        await store.recognitionTask?.value
        store.undoDelete()
        await store.recognitionTask?.value
        XCTAssertTrue(store.selected?.recognizedText?.contains("Orchard") == true)
    }

    private func renderImage(_ text: String) throws -> Payload {
        let label = Text(verbatim: text).font(.system(size: 48, weight: .medium))
            .foregroundStyle(Color.black).padding(44).background(Color.white)
        let renderer = ImageRenderer(content: label)
        renderer.scale = 2
        let data = try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        return Payload(items: [[NSPasteboard.PasteboardType.tiff.rawValue: data]])
    }
}
