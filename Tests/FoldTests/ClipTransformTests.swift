import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Fold

final class ClipTransformTests: XCTestCase {
    func testColorParsingAndFormatConversions() throws {
        let lilac = try XCTUnwrap(ClipColor.parse("#A676ED"))
        XCTAssertEqual(lilac.rgbString, "rgb(166, 118, 237)")
        XCTAssertEqual(lilac.hslString, "hsl(264, 77%, 70%)")
        XCTAssertEqual(lilac.swiftUIString, "Color(red: 0.651, green: 0.463, blue: 0.929)")

        let short = try XCTUnwrap(ClipColor.parse("#f0a"))
        XCTAssertEqual(short.rgbString, "rgb(255, 0, 170)")
        XCTAssertEqual(short.hslString, "hsl(320, 100%, 50%)")

        XCTAssertEqual(ClipColor.parse("#000000")?.hslString, "hsl(0, 0%, 0%)")
        XCTAssertEqual(ClipColor.parse("#FFFFFF")?.hslString, "hsl(0, 0%, 100%)")
        XCTAssertEqual(ClipColor.parse("#FF0000")?.hslString, "hsl(0, 100%, 50%)")
        XCTAssertEqual(ClipColor.parse("#00FF00")?.hslString, "hsl(120, 100%, 50%)")
        XCTAssertEqual(ClipColor.parse("#0000FF")?.hslString, "hsl(240, 100%, 50%)")
        XCTAssertEqual(ClipColor.parse("#FF00FF")?.hslString, "hsl(300, 100%, 50%)")

        XCTAssertNil(ClipColor.parse("A676ED"))
        XCTAssertNil(ClipColor.parse("#1234"))
        XCTAssertNil(ClipColor.parse("#GGGGGG"))
    }

    func testCleanLinkStripsTrackingParametersAndPreservesRealQuery() {
        let tracked = "https://example.com/article?utm_source=newsletter&id=42&fbclid=abc123&page=2#summary"
        XCTAssertEqual(ClipTransform.cleanLink(tracked), "https://example.com/article?id=42&page=2#summary")

        let onlyTracking = "https://example.com/post?utm_medium=social&gclid=xyz&si=shareid"
        XCTAssertEqual(ClipTransform.cleanLink(onlyTracking), "https://example.com/post")

        let alreadyClean = "https://example.com/post?id=42&sort=recent"
        XCTAssertNil(ClipTransform.cleanLink(alreadyClean))
        XCTAssertFalse(ClipTransform.canCleanLink(alreadyClean))

        XCTAssertNil(ClipTransform.cleanLink("javascript:alert(1)?utm_source=x"))
        XCTAssertNil(ClipTransform.cleanLink("file:///tmp/test.txt?utm_source=x"))
    }

    func testMarkdownLinkEscapesBracketsAndRejectsUnsafeSchemes() {
        XCTAssertEqual(
            ClipTransform.markdownLink(url: "https://example.com/docs", title: "API [v2] Guide"),
            "[API \\[v2\\] Guide](https://example.com/docs)"
        )
        XCTAssertEqual(
            ClipTransform.markdownLink(url: "https://example.com/docs", title: "   "),
            "[example.com](https://example.com/docs)"
        )
        XCTAssertNil(ClipTransform.markdownLink(url: "javascript:alert(1)", title: "Bad"))
    }

    func testVerificationCodeExtractionHandlesCommonFormats() {
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "654321"), "654321")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "008 901"), "008901")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "412-890"), "412890")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "12345678"), "12345678")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "Your verification code is 842119."), "842119")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "Code for login is 1234"), "1234")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "987654 is your 2FA code"), "987654")
        XCTAssertEqual(ClipTransform.extractVerificationCode(from: "Your sign-in code:\n554433"), "554433")
        XCTAssertNil(ClipTransform.extractVerificationCode(from: "Just a private note without digits"))
    }

    func testTextTransformsAndContextualAvailability() throws {
        let jsonClip = sampleClip(preview: #"{"b":2,"a":1}"#)
        let jsonTransforms = ClipTransform.availableTextTransforms(for: jsonClip)
        XCTAssertTrue(jsonTransforms.contains(.prettyJSON))
        XCTAssertTrue(jsonTransforms.contains(.minifyJSON))
        XCTAssertFalse(jsonTransforms.contains(.sortLines))
        let jsonPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(jsonClip.preview.utf8)]])
        let pretty = try XCTUnwrap(ClipTransform.apply(.prettyJSON, to: jsonPayload, clip: jsonClip))
        XCTAssertTrue(pretty.contains("\n"))
        XCTAssertTrue(pretty.contains(#""a" : 1"#))
        let minified = try XCTUnwrap(ClipTransform.apply(.minifyJSON, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(pretty.utf8)]]), clip: jsonClip))
        XCTAssertEqual(minified, #"{"a":1,"b":2}"#)

        let multi = sampleClip(preview: "banana\napple\nbanana\n")
        let multiTransforms = ClipTransform.availableTextTransforms(for: multi)
        XCTAssertTrue(multiTransforms.contains(.trimWhitespace))
        XCTAssertTrue(multiTransforms.contains(.singleLine))
        XCTAssertTrue(multiTransforms.contains(.sortLines))
        XCTAssertTrue(multiTransforms.contains(.removeDuplicateLines))
        XCTAssertTrue(multiTransforms.contains(.uppercase))
        XCTAssertFalse(multiTransforms.contains(.lowercase))
        XCTAssertTrue(multiTransforms.contains(.titleCase))
        XCTAssertFalse(multiTransforms.contains(.prettyJSON))

        let multiPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(multi.preview.utf8)]])
        XCTAssertEqual(ClipTransform.apply(.trimWhitespace, to: multiPayload, clip: multi), "banana\napple\nbanana")
        XCTAssertEqual(ClipTransform.apply(.singleLine, to: multiPayload, clip: multi), "banana apple banana")
        XCTAssertEqual(ClipTransform.apply(.sortLines, to: multiPayload, clip: multi), "apple\nbanana\nbanana\n")
        XCTAssertEqual(ClipTransform.apply(.removeDuplicateLines, to: multiPayload, clip: multi), "banana\napple\n")

        let padded = sampleClip(preview: "  hello   world  \n")
        let paddedPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(padded.preview.utf8)]])
        XCTAssertEqual(ClipTransform.apply(.trimWhitespace, to: paddedPayload, clip: padded), "hello   world")
        XCTAssertEqual(ClipTransform.apply(.singleLine, to: paddedPayload, clip: padded), "hello world")

        let dupes = sampleClip(preview: "beta\nalpha\nbeta\ngamma\n")
        let dupesPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(dupes.preview.utf8)]])
        XCTAssertEqual(ClipTransform.apply(.sortLines, to: dupesPayload, clip: dupes), "alpha\nbeta\nbeta\ngamma\n")
        XCTAssertEqual(ClipTransform.apply(.removeDuplicateLines, to: dupesPayload, clip: dupes), "beta\nalpha\ngamma\n")

        let encoded = sampleClip(preview: "hello%20world%21")
        let encodedPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(encoded.preview.utf8)]])
        XCTAssertTrue(ClipTransform.availableTextTransforms(for: encoded).contains(.decodeURL))
        XCTAssertEqual(ClipTransform.apply(.decodeURL, to: encodedPayload, clip: encoded), "hello world!")

        let base64 = sampleClip(preview: "SGVsbG8sIHdvcmxkIQ==")
        let base64Payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(base64.preview.utf8)]])
        XCTAssertTrue(ClipTransform.availableTextTransforms(for: base64).contains(.decodeBase64))
        XCTAssertEqual(ClipTransform.apply(.decodeBase64, to: base64Payload, clip: base64), "Hello, world!")
        XCTAssertEqual(ClipTransform.apply(.encodeBase64, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("Hello, world!".utf8)]]), clip: sampleClip(preview: "Hello, world!")), "SGVsbG8sIHdvcmxkIQ==")

        let plainWord = sampleClip(preview: "Test")
        XCTAssertFalse(ClipTransform.availableTextTransforms(for: plainWord).contains(.decodeBase64))
    }

    @MainActor
    func testPrivateVerificationCodeRestoreRequiresAuthConcealsAndPreservesOriginal() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let message = "Your verification code is 842119."
        let clip = try fixture.copy(message)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertEqual(clip.privateKind, .verificationCode)
        XCTAssertEqual(clip.alternateTransform, .verificationCode)
        XCTAssertTrue(ClipTransform.availableTextTransforms(for: clip).isEmpty)

        fixture.board.clearContents()
        fixture.board.setString("Preserved", forType: .string)
        XCTAssertFalse(store.restore(clip, transform: .verificationCode, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "Preserved")

        let grant = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: grant, transform: .verificationCode, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "842119")
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        XCTAssertFalse(store.restore(clip, grant: grant, transform: .verificationCode, authorizeFile: { _ in nil }))

        store.lockPrivateClips()
        XCTAssertNil(fixture.board.string(forType: .string))

        let verifyGrant = await store.authorize(clip, reason: "Verify")
        let stored = try fixture.library.payload(for: clip.id, grant: verifyGrant)
        XCTAssertEqual(Clipboard.plainText(stored), message)
    }

    @MainActor
    func testRecognizedTextRestoreWorksForPublicImagesAndBlocksPrivateImages() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aK6kAAAAASUVORK5CYII="))
        let payload = Payload(items: [["public.png": png]])
        XCTAssertTrue(Clipboard.write(payload, to: fixture.board))
        store.capture(source: nil)
        let imageClip = try XCTUnwrap(store.selected)
        XCTAssertEqual(imageClip.kind, .image)
        await store.recognitionTask?.value
        XCTAssertFalse(imageClip.hasRecognizedText)
        XCTAssertNil(imageClip.alternateTransform)
        XCTAssertFalse(store.restore(imageClip, transform: .recognizedText, authorizeFile: { _ in nil }))

        store.indexRecognizedText("Invoice #4092", for: imageClip.storageID)
        let indexed = try XCTUnwrap(store.selected)
        XCTAssertTrue(indexed.hasRecognizedText)
        XCTAssertEqual(indexed.alternateTransform, .recognizedText)
        XCTAssertTrue(store.restore(indexed, transform: .recognizedText, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "Invoice #4092")
        XCTAssertEqual(try fixture.library.payload(for: indexed.id).items, payload.items)

        store.protect(indexed)
        let locked = try XCTUnwrap(store.selected)
        XCTAssertFalse(locked.hasRecognizedText)
        XCTAssertNil(locked.alternateTransform)
        XCTAssertFalse(store.restore(locked, transform: .recognizedText, authorizeFile: { _ in nil }))
    }

    @MainActor
    func testFilePathRestoreLinkURLAndExistingFilesRespectPrivacy() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store

        let link = try fixture.copy("https://example.com/guide?utm_source=mail&section=2")
        XCTAssertEqual(store.linkURL(for: link)?.absoluteString, "https://example.com/guide?utm_source=mail&section=2")
        XCTAssertTrue(store.restore(link, transform: .cleanLink, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "https://example.com/guide?section=2")
        XCTAssertTrue(store.restore(link, transform: .markdownLink, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "[guide · example.com](https://example.com/guide?utm_source=mail&section=2)")
        store.protect(link)
        XCTAssertNil(store.linkURL(for: try XCTUnwrap(store.history.clips.first { $0.id == link.id })))

        let fileA = fixture.folder.resolvingSymlinksInPath().appendingPathComponent("alpha.txt")
        let fileB = fixture.folder.resolvingSymlinksInPath().appendingPathComponent("beta.txt")
        try Data("a".utf8).write(to: fileA)
        try Data("b".utf8).write(to: fileB)
        let filesPayload = FileClips.capture([fileA, fileB])
        XCTAssertTrue(Clipboard.write(filesPayload, to: fixture.board))
        store.capture(source: nil)
        let filesClip = try XCTUnwrap(store.selected)
        XCTAssertEqual(filesClip.kind, .files)
        XCTAssertEqual(filesClip.alternateTransform, .filePath)
        XCTAssertEqual(store.existingFileURLs(for: filesClip).map(\.lastPathComponent), ["alpha.txt", "beta.txt"])

        XCTAssertTrue(store.restore(filesClip, transform: .filePath, authorizeFile: { _ in nil }))
        let copiedPaths = try XCTUnwrap(fixture.board.string(forType: .string))
        XCTAssertEqual(copiedPaths.components(separatedBy: "\n").map { URL(fileURLWithPath: $0).lastPathComponent }, ["alpha.txt", "beta.txt"])
        XCTAssertEqual(try fixture.library.payload(for: filesClip.id).items.count, 2)

        try FileManager.default.removeItem(at: fileB)
        XCTAssertEqual(store.existingFileURLs(for: filesClip).map(\.lastPathComponent), ["alpha.txt"])

        store.protect(filesClip)
        let privateFiles = try XCTUnwrap(store.history.clips.first { $0.id == filesClip.id })
        XCTAssertTrue(store.existingFileURLs(for: privateFiles).isEmpty)
        XCTAssertNil(privateFiles.alternateTransform)
    }

    @MainActor
    func testRichTextTransformIsNonDestructive() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let html = Data("<b>hello world</b>".utf8)
        let payload = Payload(items: [[
            NSPasteboard.PasteboardType.string.rawValue: Data("  hello world  ".utf8),
            NSPasteboard.PasteboardType.html.rawValue: html
        ]])
        XCTAssertTrue(Clipboard.write(payload, to: fixture.board))
        store.capture(source: nil)
        let clip = try XCTUnwrap(store.selected)

        XCTAssertTrue(store.restore(clip, transform: .uppercase, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "  HELLO WORLD  ")
        XCTAssertNil(fixture.board.data(forType: .html))
        let stored = try fixture.library.payload(for: clip.id)
        XCTAssertEqual(stored.items.first?[NSPasteboard.PasteboardType.html.rawValue], html)
    }

    func testOpenShortcutAndActionBuilderCoverage() throws {
        let open = ShelfShortcuts.match(ShelfKeypress(
            keyCode: 0,
            characters: "o",
            charactersIgnoringModifiers: "o",
            modifiers: .command,
            editing: false,
            queryIsEmpty: true,
            previewOpen: false
        ))
        XCTAssertEqual(open, .openItem)
        XCTAssertFalse(ShelfShortcuts.repeats(.openItem))
        XCTAssertNil(ShelfShortcuts.match(ShelfKeypress(
            keyCode: 0,
            characters: "o",
            charactersIgnoringModifiers: "o",
            modifiers: .command,
            editing: true,
            queryIsEmpty: true,
            previewOpen: false
        )))
        XCTAssertNil(ShelfShortcuts.match(ShelfKeypress(
            keyCode: 0,
            characters: "o",
            charactersIgnoringModifiers: "o",
            modifiers: .command,
            editing: false,
            queryIsEmpty: true,
            previewOpen: true
        )))

        var otpClip = sampleClip(preview: "Verification code")
        otpClip.privateKind = .verificationCode
        let otpActions = ClipActionBuilder.transformActions(for: otpClip, canInsert: true, transform: { _ in }, openItem: {})
        XCTAssertEqual(otpActions.map(\.title), ["Paste Code Only"])

        var passwordClip = sampleClip(preview: "Password")
        passwordClip.privateKind = .password
        let passwordActions = ClipActionBuilder.transformActions(for: passwordClip, canInsert: false, transform: { _ in }, openItem: {})
        XCTAssertEqual(passwordActions.map(\.title), ["Copy as Plain Text"])

        let linkClip = Clip(
            id: UUID(),
            digest: "link-digest",
            date: .now,
            source: "Safari",
            kind: .link,
            preview: "https://example.com/item?utm_source=test&id=5",
            detail: "example.com",
            size: 40
        )
        let linkActions = ClipActionBuilder.transformActions(for: linkClip, canInsert: true, transform: { _ in }, openItem: {})
        XCTAssertEqual(linkActions.map(\.title), ["Paste as Plain Text", "Open Link", "Paste Clean Link", "Paste as Markdown Link"])

        let colorClip = Clip(
            id: UUID(),
            digest: "color-digest",
            date: .now,
            source: "Notes",
            kind: .color,
            preview: "#A676ED",
            detail: "HEX",
            size: 7
        )
        let colorActions = ClipActionBuilder.transformActions(for: colorClip, canInsert: false, transform: { _ in }, openItem: {})
        XCTAssertEqual(colorActions.map(\.title), ["Copy as Plain Text", "Copy Color As"])
        XCTAssertEqual(colorActions.last?.children.count, 3)

        let filesClip = Clip(
            id: UUID(),
            digest: "files-digest",
            date: .now,
            source: "Finder",
            kind: .files,
            preview: "one.txt\ntwo.txt",
            detail: "2 files",
            size: 20
        )
        let filesActions = ClipActionBuilder.transformActions(for: filesClip, canInsert: true, transform: { _ in }, openItem: {})
        XCTAssertEqual(filesActions.map(\.title), ["Paste File Paths", "Reveal in Finder"])

        var imageClip = Clip(
            id: UUID(),
            digest: "img-digest",
            date: .now,
            source: "Preview",
            kind: .image,
            preview: "Image",
            detail: "100 × 100",
            size: 100
        )
        XCTAssertTrue(ClipActionBuilder.transformActions(for: imageClip, canInsert: true, transform: { _ in }, openItem: {}).isEmpty)
        imageClip.recognizedText = "Receipt total $12.50"
        XCTAssertEqual(
            ClipActionBuilder.transformActions(for: imageClip, canInsert: true, transform: { _ in }, openItem: {}).map(\.title),
            ["Paste Text from Image"]
        )
    }

    @MainActor
    func testColorLinkAndRecognizedImageCardsLayoutCleanlyInLightAndDark() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.destinationName = "Notes"
        let color = try fixture.copy("#A676ED")
        let link = try fixture.copy("https://example.com/guide?utm_source=mail&id=7")
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aK6kAAAAASUVORK5CYII="))
        XCTAssertTrue(Clipboard.write(Payload(items: [["public.png": png]]), to: fixture.board))
        store.capture(source: nil)
        let capturedImage = try XCTUnwrap(store.history.clips.first)
        await store.recognitionTask?.value
        store.indexRecognizedText("Invoice #4092", for: capturedImage.storageID)
        let imageClip = try XCTUnwrap(store.history.clips.first { $0.id == capturedImage.id })
        XCTAssertTrue(imageClip.hasRecognizedText)
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/verification/fold-previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .dark ? "dark" : "light"
            for (name, clip) in [("color-card", color), ("link-card", link), ("ocr-image-card", imageClip)] {
                store.selection = clip.id
                let frames = FrameStore()
                let size = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
                let shelf = HistorySplitView(store: store, canPaste: { true }, frameStore: frames)
                    .environment(\.colorScheme, scheme)
                measureFrames(shelf, size: size, scheme: scheme)
                let button = try XCTUnwrap(frames.frames["paste"], "\(name) \(tag)")
                let meta = try XCTUnwrap(frames.frames["card-meta"], "\(name) \(tag)")
                XCTAssertLessThan(meta.maxX, button.minX, "\(name) \(tag)")
                XCTAssertLessThanOrEqual(button.maxX, size.width - 12, "\(name) \(tag)")
                if name == "color-card" {
                    let formats = try XCTUnwrap(frames.frames["color-formats"], "\(name) \(tag)")
                    XCTAssertGreaterThan(formats.width, 160, "\(name) \(tag)")
                }
                let card = ClipCard(
                    clip: clip,
                    canPaste: true,
                    destination: "Notes",
                    copyRecognizedText: clip.hasRecognizedText ? {} : nil,
                    openLink: clip.kind == .link ? {} : nil,
                    load: { store.previewPayload(clip) },
                    paste: {},
                    copy: {},
                    favorite: {},
                    delete: {}
                )
                .padding(16)
                .frame(width: 520, height: 420)
                .background(scheme == .dark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color(red: 0.895, green: 0.91, blue: 0.935))
                .environment(\.colorScheme, scheme)
                let rep = try renderCard(card, size: CGSize(width: 520, height: 420))
                try rep.representation(using: .png, properties: [:])?.write(
                    to: folder.appendingPathComponent("\(name)-\(tag).png")
                )
            }
        }
    }

    @MainActor
    private func measureFrames<V: View>(_ root: V, size: CGSize, scheme: ColorScheme) {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: root.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        window.layoutIfNeeded()
        window.close()
    }

    @MainActor
    private func renderCard<V: View>(_ root: V, size: CGSize) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: root)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        let image = try XCTUnwrap(renderer.nsImage)
        return try XCTUnwrap(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
    }
}
