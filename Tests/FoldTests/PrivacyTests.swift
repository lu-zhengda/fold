import AppKit
import CryptoKit
import XCTest
@testable import Fold

@MainActor
final class AuthenticationStub: UserAuthenticator {
    var allow = true
    var requests = 0
    var cancellations = 0
    var onVerify: (() -> Void)?

    func verify(reason: String) async -> Bool {
        requests += 1
        onVerify?()
        return allow
    }

    func cancel() { cancellations += 1 }
}

@MainActor
final class SampleShelf {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    let auth = AuthenticationStub()
    let defaults: UserDefaults
    let library: Library
    let store: ShelfStore
    let domain = "FoldTests." + UUID().uuidString

    init() throws {
        let preferences = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults = preferences
        library = try Library(folder: folder)
        let clock = TimeBox()
        self.clock = clock
        let session = PrivateSession(authenticator: auth, now: { clock.time })
        store = ShelfStore(library: library, pasteboard: board, defaults: preferences, session: session)
    }

    final class TimeBox { var time: TimeInterval = 0 }
    let clock: TimeBox

    @discardableResult
    func copy(_ text: String, concealed: Bool = false, source: NSRunningApplication? = nil) throws -> Clip {
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if concealed { item.setData(Data(), forType: Clipboard.concealedType) }
        XCTAssertTrue(board.writeObjects([item]))
        store.capture(source: source)
        return try XCTUnwrap(store.history.clips.first)
    }

    func finish() {
        store.lockPrivateClips()
        defaults.removePersistentDomain(forName: domain)
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)
    }
}

final class PrivacyTests: XCTestCase {
    private final class TestKeys: HistoryKeyProvider {
        var existing: SymmetricKey?
        var creations = 0

        func key(create: Bool) throws -> SymmetricKey {
            if let existing { return existing }
            guard create else { throw HistoryError.missingKey }
            let generated = SymmetricKey(size: .bits256)
            existing = generated
            creations += 1
            return generated
        }
    }

    private func sample(_ text: String) -> Payload {
        Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)]])
    }

    func testInvalidRetentionMetadataIsRejectedBeforeMigrationOrCleanup() throws {
        for sealed in [false, true] {
            for invalidLimit in [false, true] {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: folder) }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let index = folder.appendingPathComponent("History.plist")
                let orphan = folder.appendingPathComponent(UUID().uuidString + ".clip")
                try Data([1]).write(to: orphan)
                let clip = Clip(id: UUID(), digest: "fixture", date: .now, source: "Editor", kind: .text,
                                preview: "Draft", detail: "Text", size: invalidLimit ? 5 : .max)
                let history = History(clips: [clip], unpinnedLimit: invalidLimit ? -1 : 100)
                let bytes = try sealed ? Library.testCipher.seal(history, name: index.lastPathComponent)
                    : PropertyListEncoder().encode(history)
                try bytes.write(to: index)
                XCTAssertThrowsError(try Library(folder: folder))
                XCTAssertEqual(try Data(contentsOf: index), bytes)
                XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
            }
        }
    }

    func testMissingKeyOrDamagedIndexNeverGeneratesAReplacement() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let provider = TestKeys()
        let clip: Clip
        do {
            let library = try Library.open(folder: folder, keychain: provider)
            clip = try XCTUnwrap(library.record(sample("example"), source: "Notes"))
            XCTAssertThrowsError(try Library.open(folder: folder, keychain: provider)) { error in
                guard case HistoryError.inUse = error else { return XCTFail("Expected exclusive ownership") }
            }
            XCTAssertEqual(try library.payload(for: clip.id).items, sample("example").items)
        }
        let original = provider.existing
        XCTAssertEqual(provider.creations, 1)
        let index = folder.appendingPathComponent("History.plist")
        let backup = try Data(contentsOf: index)
        provider.existing = nil
        XCTAssertThrowsError(try Library.open(folder: folder, keychain: provider)) { error in
            guard case HistoryError.missingKey = error else { return XCTFail("Unexpected credential error") }
        }
        XCTAssertEqual(try Data(contentsOf: index), backup)
        var broken = backup
        broken[0] ^= 1
        try broken.write(to: index)
        XCTAssertThrowsError(try Library.open(folder: folder, keychain: provider))
        XCTAssertEqual(try Data(contentsOf: index), broken)
        try FileManager.default.removeItem(at: index)
        XCTAssertThrowsError(try Library.open(folder: folder, keychain: provider))
        XCTAssertEqual(provider.creations, 1)
        provider.existing = original
        try backup.write(to: index)
        let recovered = try Library.open(folder: folder, keychain: provider)
        XCTAssertEqual(try recovered.payload(for: clip.id).items, sample("example").items)
    }

    func testRecopyRepairsAMissingPayloadWithoutDroppingItsPrivacyOrPins() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let contents = sample("Sample text")
        let saved = try XCTUnwrap(library.record(contents, source: "Notes"))
        try library.update {
            $0.clips[0].protect(as: .other)
            $0.clips[0].boards.insert(Board.favorites.id)
        }
        try FileManager.default.removeItem(at: folder.appendingPathComponent(saved.storageID.uuidString + ".clip"))
        let restored = try XCTUnwrap(library.record(contents, source: "TextEdit"))
        XCTAssertEqual(restored.id, saved.id)
        XCTAssertNotEqual(restored.storageID, saved.storageID)
        XCTAssertTrue(restored.isPrivate)
        XCTAssertTrue(restored.boards.contains(Board.favorites.id))
        let bytes = try Library.testCipher.read(Payload.self, from: folder.appendingPathComponent(restored.storageID.uuidString + ".clip"))
        XCTAssertEqual(bytes.items, contents.items)
    }

    func testAllStoredContentEncryptedAndBoundToEachFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library(folder: folder)
        let text = "A unique unmarked sample payload " + UUID().uuidString
        let first = try XCTUnwrap(library.record(sample(text), source: "Sample App"))
        let second = try XCTUnwrap(library.record(sample("Something else"), source: "Other App"))
        let index = folder.appendingPathComponent("History.plist")
        let bytes = try Data(contentsOf: index)
        XCTAssertTrue(HistoryCipher.isSealed(bytes))
        XCTAssertNil(bytes.range(of: Data(text.utf8)))
        XCTAssertThrowsError(try PropertyListDecoder().decode(History.self, from: bytes))
        let url = folder.appendingPathComponent(first.storageID.uuidString + ".clip")
        let body = try Data(contentsOf: url)
        XCTAssertTrue(HistoryCipher.isSealed(body))
        XCTAssertNil(body.range(of: Data(text.utf8)))
        let wrong = HistoryCipher(key: SymmetricKey(size: .bits256))
        XCTAssertThrowsError(try Library(folder: folder, cipher: wrong))
        XCTAssertEqual(try Data(contentsOf: index), bytes)
        XCTAssertEqual(try Data(contentsOf: url), body)
        let other = folder.appendingPathComponent(second.storageID.uuidString + ".clip")
        try body.write(to: other)
        XCTAssertThrowsError(try library.payload(for: second.id))
        var corrupt = bytes
        corrupt[corrupt.count - 1] ^= 1
        try corrupt.write(to: index)
        XCTAssertThrowsError(try Library(folder: folder))
        try FileManager.default.removeItem(at: index)
        XCTAssertThrowsError(try Library(folder: folder))
        XCTAssertEqual(try Data(contentsOf: url), body)
    }

    func testLegacyMigrationStagesBeforeCommitAndProtectsOldPreviews() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var history = History()
        history.unpinnedLimit = 100
        let content = ["Your verification code is 123456", "Not confidential"]
        let encoder = PropertyListEncoder()
        var original: [URL] = []
        for text in content {
            let payload = sample(text)
            var clip = Clipboard.describe(payload, source: "Test", digest: payload.digest)
            clip.boards.insert(Board.favorites.id)
            history.clips.append(clip)
            original.append(folder.appendingPathComponent(clip.storageID.uuidString + ".clip"))
        }
        let index = folder.appendingPathComponent("History.plist")
        let oldBytes = try encoder.encode(history)
        try oldBytes.write(to: index)
        try encoder.encode(sample(content[0])).write(to: original[0])
        try Data("invalid".utf8).write(to: original[1])
        XCTAssertThrowsError(try Library(folder: folder))
        XCTAssertEqual(try Data(contentsOf: index), oldBytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
        try encoder.encode(sample(content[1])).write(to: original[1])
        let migrated = try Library(folder: folder)
        XCTAssertEqual(migrated.history.clips.map(\.id), history.clips.map(\.id))
        XCTAssertEqual(migrated.history.clips.first?.boards, [Board.favorites.id])
        XCTAssertEqual(migrated.history.clips.first?.privateKind, .verificationCode)
        XCTAssertEqual(migrated.history.unpinnedLimit, 100)
        XCTAssertFalse(migrated.history.clips[0].matches("123456"))
        XCTAssertThrowsError(try migrated.payload(for: history.clips[0].id))
        for url in original { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path)) }
        let reopened = try Library(folder: folder)
        XCTAssertEqual(reopened.history, migrated.history)
        XCTAssertEqual(try reopened.payload(for: history.clips[1].id).items, sample(content[1]).items)
    }

    func testLegacyMigrationUsesSurvivingDuplicateWhenNewestPayloadIsMissing() throws {
        for variant in ["Example", "Example\n"] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let missing = sample("Example")
            let surviving = sample(variant)
            let encoder = PropertyListEncoder()
            var newest = Clipboard.describe(missing, source: "Notes", digest: missing.digest)
            newest.matchingDigest = missing.textDigest
            newest.boards.insert(Board.favorites.id)
            newest.rename(to: "Personal")
            let existing = Clipboard.describe(surviving, source: "TextEdit", digest: surviving.digest)
            try encoder.encode(surviving).write(to: folder.appendingPathComponent(existing.storageID.uuidString + ".clip"))
            let history = History(clips: [newest, existing])
            try encoder.encode(history).write(to: folder.appendingPathComponent("History.plist"))
            let library = try Library(folder: folder)
            XCTAssertEqual(library.history.clips.count, 1)
            let restored = try XCTUnwrap(library.history.clips.first)
            XCTAssertEqual(restored.digest, surviving.digest)
            XCTAssertEqual(restored.source, newest.source)
            XCTAssertEqual(restored.date, newest.date)
            XCTAssertEqual(restored.customName, newest.customName)
            XCTAssertEqual(restored.boards, newest.boards)
            XCTAssertEqual(try library.payload(for: restored.id).items, surviving.items)
        }
    }

    func testSensitivePatternsAndNegativeExamples() {
        let tests: [(String, PrivateKind)] = [
            ("API_KEY=example-only", .apiKey), ("-----BEGIN PRIVATE KEY-----", .privateKey),
            ("Bearer example-value", .token), ("Password: sample-value", .password),
            ("654321", .verificationCode), ("008 901", .verificationCode), ("Code for login is 1234", .verificationCode),
            ("https://example.com/?token=fixture-value", .token),
            ("MY_APP_API_KEY = example-only", .apiKey),
            ("refresh-token='example-value'", .token),
            ("APP_PASSWORD=sample", .password),
            ("https://person:sample@example.org", .password)
        ]
        for (text, expected) in tests {
            XCTAssertEqual(PrivateKind.classify(text), expected)
            XCTAssertEqual(PrivateKind.classify(sample(text)), expected)
        }
        for text in ["Meeting at 12:30", "issue #241", "https://example.com/guide", "Password preferences", "#AABBCC", "123"] {
            XCTAssertNil(PrivateKind.classify(text))
        }
        let multi = Payload(items: sample("Normal title").items + sample("Verification code 987654").items)
        XCTAssertEqual(PrivateKind.classify(multi), .verificationCode)
    }

    func testRepeatedPunctuationDoesNotTurnDetectionIntoAQuadraticScan() {
        let text = String(repeating: "a-", count: 10_000)
        let start = ContinuousClock.now
        XCTAssertNil(PrivateKind.classify(text))
        XCTAssertEqual(PrivateKind.classify(text + "\nrefresh_token: sample-value"), .token)
        XCTAssertLessThan(start.duration(to: .now), .seconds(2))
    }

    @MainActor
    func testMarkedItemsAreProtectedAcrossRecopyAndRelaunch() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let original = "ordinary sample " + UUID().uuidString
        let clip = try fixture.copy(original, concealed: true)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertFalse(clip.preview.contains(original))
        XCTAssertNil(fixture.store.previewPayload(clip))
        XCTAssertThrowsError(try fixture.library.payload(for: clip.id))
        fixture.store.toggle(clip, on: .favorites)
        fixture.store.change { $0.clips[0].rename(to: "Example login") }
        let recopy = try fixture.copy(original)
        XCTAssertEqual(recopy.id, clip.id)
        XCTAssertTrue(recopy.isPrivate)
        XCTAssertTrue(recopy.matches("Example login"))
        XCTAssertTrue(recopy.matches("type:private"))
        XCTAssertTrue(recopy.matches("password"))
        XCTAssertFalse(recopy.matches(original))
        let reopened = try Library(folder: fixture.folder)
        XCTAssertTrue(reopened.history.clips[0].isPrivate)
        XCTAssertEqual(reopened.history.clips[0].boards, [Board.favorites.id])
        var rich = sample(original)
        rich.items[0]["public.html"] = Data("<p>Example</p>".utf8)
        try reopened.record(rich, source: "Example")
        XCTAssertEqual(reopened.history.clips.count, 1)
        XCTAssertTrue(reopened.history.clips[0].isPrivate)
        XCTAssertNotEqual(reopened.history.clips[0].storageID, recopy.storageID)
    }

    @MainActor
    func testGrantIsScopedSingleUseAndRevokedByLock() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("Example A", concealed: true)
        let second = try fixture.copy("Example B", concealed: true)
        let grant = await store.authorize(first, reason: "Test")
        XCTAssertFalse(store.restore(second, grant: grant, authorizeFile: { _ in nil }))
        XCTAssertTrue(store.restore(first, grant: grant, authorizeFile: { _ in nil }))
        XCTAssertFalse(store.restore(first, grant: grant, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "Example A")
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        let cached = await store.authorize(second, reason: "Test")
        XCTAssertEqual(fixture.auth.requests, 1)
        store.lockPrivateClips()
        XCTAssertNil(fixture.board.string(forType: .string))
        XCTAssertFalse(store.restore(second, grant: cached, authorizeFile: { _ in nil }))
        await store.toggleReveal(first)
        XCTAssertNotNil(store.revealed)
        XCTAssertEqual(fixture.auth.requests, 2)
        store.move(1)
        XCTAssertNil(store.revealed)
        fixture.clock.time = 61
        await store.toggleReveal(second)
        XCTAssertEqual(fixture.auth.requests, 3)
        store.query = "private"
        XCTAssertNil(store.revealed)
    }

    @MainActor
    func testCachedGrantAndFileAuthorizationEndAtTheSessionDeadline() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Example", concealed: true)
        let store = fixture.store
        let initial = await store.authorize(clip, reason: "Test")
        fixture.clock.time = 6
        XCTAssertFalse(store.restore(clip, grant: initial, authorizeFile: { _ in nil }))
        fixture.clock.time = 59.5
        let pending = await store.authorize(clip, reason: "Test")
        let opening = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(opening?.permits(clip) == true)
        XCTAssertFalse(opening?.revoked == true)
        fixture.clock.time = 60
        XCTAssertTrue(opening?.revoked == true)
        XCTAssertFalse(store.restore(clip, grant: pending, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.auth.requests, 1)
        let fresh = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: fresh, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.auth.requests, 2)
        store.preferences.sessionSeconds = 0
        let first = await store.authorize(clip, reason: "Test")
        let second = await store.authorize(clip, reason: "Test")
        XCTAssertEqual(fixture.auth.requests, 4)
        XCTAssertFalse(store.restore(clip, grant: first, authorizeFile: { _ in nil }))
        XCTAssertTrue(store.restore(clip, grant: second, authorizeFile: { _ in nil }))
    }

    @MainActor
    func testShortRemainingSessionConcealsARevealedClipAutomatically() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Example", concealed: true)
        _ = await fixture.store.authorize(clip, reason: "Test")
        fixture.clock.time = 59.95
        await fixture.store.toggleReveal(clip)
        XCTAssertNotNil(fixture.store.revealed)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(fixture.store.revealed)
        XCTAssertEqual(fixture.auth.requests, 1)
    }

    @MainActor
    func testAuthenticationFailureAndLockDuringPromptDoNotRestore() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Protected sample", concealed: true)
        let board = fixture.board
        board.clearContents()
        board.setString("Preserved", forType: .string)
        fixture.auth.allow = false
        await fixture.store.toggleReveal(clip)
        XCTAssertNil(fixture.store.revealed)
        XCTAssertFalse(fixture.store.restore(clip, authorizeFile: { _ in nil }))
        fixture.auth.allow = true
        fixture.auth.onVerify = { [weak store = fixture.store] in store?.lockPrivateClips() }
        let grant = await fixture.store.authorize(clip, reason: "Test")
        XCTAssertNil(grant)
        XCTAssertNil(fixture.store.revealed)
        XCTAssertEqual(board.string(forType: .string), "Preserved")
    }

    @MainActor
    func testProtectingClipRemovesCopiedTitlesAndSensitiveAliases() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Sample hidden title\nOther text")
        fixture.store.change { $0.clips[0].rename(to: clip.listTitle) }
        fixture.store.protect(clip)
        let privateClip = try XCTUnwrap(fixture.store.selected)
        XCTAssertNil(privateClip.customName)
        XCTAssertFalse(privateClip.matches("hidden title"))
        fixture.store.change { $0.clips[0].rename(to: "Verification code 842119") }
        XCTAssertNil(fixture.store.selected?.customName)
        fixture.store.change { $0.clips[0].rename(to: "Office login") }
        XCTAssertEqual(fixture.store.selected?.listTitle, "Office login")
        XCTAssertEqual(try Library(folder: fixture.folder).history.clips.first?.customName, "Office login")
    }

    @MainActor
    func testRevokedFileRestoreKeepsNewerClipboardAndProtectedFilesCarryTheirMarker() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let file = fixture.folder.resolvingSymlinksInPath().appendingPathComponent("note.txt")
        try Data("sample".utf8).write(to: file)
        var files = FileClips.capture([file])
        let original = try fixture.copy("Already on clipboard")
        XCTAssertThrowsError(try FileClips.restore(&files, to: fixture.board, canPublish: { false }, authorize: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), original.preview)
        XCTAssertTrue(Clipboard.write(files, to: fixture.board, concealed: true))
        fixture.store.capture(source: nil)
        let clip = try XCTUnwrap(fixture.store.selected)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertEqual(clip.kind, .files)
        XCTAssertFalse(clip.matches("note.txt"))
        let grant = await fixture.store.authorize(clip, reason: "Test")
        XCTAssertTrue(fixture.store.restore(clip, grant: grant, authorizeFile: { _ in nil }))
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        let restored = try XCTUnwrap(Clipboard.read(fixture.board))
        XCTAssertEqual(restored.items.count, 1)
        let bytes = try XCTUnwrap(restored.items.first?[NSPasteboard.PasteboardType.fileURL.rawValue])
        let received = try XCTUnwrap(URL(dataRepresentation: bytes, relativeTo: nil))
        let fileID = try XCTUnwrap(file.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier)
        let receivedID = try XCTUnwrap(received.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier)
        XCTAssertTrue(fileID.isEqual(receivedID))
        XCTAssertEqual(try Data(contentsOf: received), Data("sample".utf8))
        fixture.store.lockPrivateClips()
        XCTAssertNil(fixture.board.data(forType: .fileURL))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    @MainActor
    func testManualProtectionAndRestoredClipboardRevision() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let plain = try fixture.copy("Example text")
        store.protect(plain)
        let clip = try XCTUnwrap(store.selected)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertNil(store.previewPayload(plain))
        XCTAssertFalse(store.restore(plain, authorizeFile: { _ in nil }))
        XCTAssertFalse(clip.matches("Example text"))
        let grant = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: grant, authorizeFile: { _ in nil }))
        fixture.board.clearContents()
        fixture.board.setString("Newer text", forType: .string)
        store.lockPrivateClips()
        XCTAssertEqual(fixture.board.string(forType: .string), "Newer text")
        await store.removeProtection(clip)
        XCTAssertEqual(store.selected?.preview, "Example text")
        XCTAssertEqual(store.selected?.isPrivate, false)
    }
}
