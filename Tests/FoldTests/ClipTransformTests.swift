import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Fold

final class ClipTransformTests: XCTestCase {
    func testPrettyJSONExpansionIsBoundedDuringDiscoveryAndRestore() {
        let depth = 256
        let raw = String(repeating: "[", count: depth) + String(repeating: "1,", count: 41_000)
            + "0" + String(repeating: "]", count: depth)
        XCTAssertLessThan(raw.utf8.count, ClipTransform.maxDiscoveryBytes)
        XCTAssertFalse(ClipTransform.available(for: .text, text: raw).contains(.prettyJSON))
        let payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(raw.utf8)]])
        let result = ClipTransform.apply(.prettyJSON, to: payload, clip: sampleClip(preview: "Nested JSON"))
        XCTAssertNil(result?.utf8.count)
    }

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

        let onlyTracking = "https://example.com/post?utm_medium=social&gclid=xyz"
        XCTAssertEqual(ClipTransform.cleanLink(onlyTracking), "https://example.com/post")

        XCTAssertEqual(
            ClipTransform.cleanLink("https://example.com/post?utm_medium=social&si=shareid"),
            "https://example.com/post?si=shareid"
        )
        XCTAssertNil(ClipTransform.cleanLink("https://example.com/post?si=shareid"))
        XCTAssertNil(ClipTransform.cleanLink("https://notyoutube.com/watch?v=1&si=abc"))
        XCTAssertEqual(
            ClipTransform.cleanLink("https://www.youtube.com/watch?v=abc123&si=sharetoken"),
            "https://www.youtube.com/watch?v=abc123"
        )
        XCTAssertEqual(
            ClipTransform.cleanLink("https://youtu.be/abc123?si=sharetoken"),
            "https://youtu.be/abc123"
        )
        XCTAssertEqual(
            ClipTransform.cleanLink("https://music.youtube.com/watch?v=abc123&si=sharetoken"),
            "https://music.youtube.com/watch?v=abc123"
        )
        XCTAssertEqual(
            ClipTransform.cleanLink("https://open.spotify.com/track/42?si=sharetoken"),
            "https://open.spotify.com/track/42"
        )
        XCTAssertEqual(
            ClipTransform.cleanLink("https://spoti.fi/abc?si=sharetoken"),
            "https://spoti.fi/abc"
        )

        let alreadyClean = "https://example.com/post?id=42&sort=recent"
        XCTAssertNil(ClipTransform.cleanLink(alreadyClean))
        XCTAssertEqual(
            ClipTransform.cleanLink("https://example.com/?key=a%2Bb&%75tm_source=x&key=c+d&flag&empty=&x=%26%3d%2f#end"),
            "https://example.com/?key=a%2Bb&key=c+d&flag&empty=&x=%26%3d%2f#end"
        )

        XCTAssertNil(ClipTransform.cleanLink("javascript:alert(1)?utm_source=x"))
        XCTAssertNil(ClipTransform.cleanLink("file://example.com/document.txt?utm_source=x"))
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
        XCTAssertEqual(
            ClipTransform.markdownLink(url: "https://example.com/a)b?q=(x)", title: "Docs"),
            #"[Docs](https://example.com/a\)b?q=\(x\))"#
        )
        XCTAssertNil(ClipTransform.markdownLink(url: "javascript:alert(1)", title: "Bad"))
    }

    func testTextTransformsAndContextualAvailability() throws {
        let jsonClip = sampleClip(preview: #"{"b":2,"a":1}"#)
        let jsonTransforms = ClipTransform.available(for: .text, text: jsonClip.preview)
        XCTAssertTrue(jsonTransforms.contains(.prettyJSON))
        XCTAssertFalse(jsonTransforms.contains(.minifyJSON))
        XCTAssertFalse(jsonTransforms.contains(.sortLines))
        let jsonPayload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(jsonClip.preview.utf8)]])
        let pretty = try XCTUnwrap(ClipTransform.apply(.prettyJSON, to: jsonPayload, clip: jsonClip))
        XCTAssertEqual(pretty, "{\n  \"b\": 2,\n  \"a\": 1\n}")
        XCTAssertTrue(ClipTransform.available(for: .text, text: pretty).contains(.minifyJSON))
        XCTAssertFalse(ClipTransform.available(for: .text, text: pretty).contains(.prettyJSON))
        let minified = try XCTUnwrap(ClipTransform.apply(.minifyJSON, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(pretty.utf8)]]), clip: jsonClip))
        XCTAssertEqual(minified, #"{"b":2,"a":1}"#)

        let multi = sampleClip(preview: "banana\napple\nbanana\n")
        let multiTransforms = ClipTransform.available(for: .text, text: multi.preview)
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
        XCTAssertTrue(ClipTransform.available(for: .text, text: encoded.preview).contains(.decodeURL))
        XCTAssertEqual(ClipTransform.apply(.decodeURL, to: encodedPayload, clip: encoded), "hello world!")

        let base64 = sampleClip(preview: "SGVsbG8sIHdvcmxkIQ==")
        let base64Payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(base64.preview.utf8)]])
        XCTAssertTrue(ClipTransform.available(for: .text, text: base64.preview).contains(.decodeBase64))
        XCTAssertEqual(ClipTransform.apply(.decodeBase64, to: base64Payload, clip: base64), "Hello, world!")
        XCTAssertEqual(ClipTransform.apply(.encodeBase64, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("Hello, world!".utf8)]]), clip: sampleClip(preview: "Hello, world!")), "SGVsbG8sIHdvcmxkIQ==")

        let plainWord = sampleClip(preview: "Test")
        XCTAssertFalse(ClipTransform.available(for: .text, text: plainWord.preview).contains(.decodeBase64))
    }

    func testJSONFormattingPreservesNumbersDuplicatesKeyOrderEscapesUnicodeAndEmptyContainers() throws {
        let raw = #"{"price":1.10,"sci":1e2,"longDec":0.123456789012345678901234567890,"bigInt":9007199254740993,"dup":1,"dup":2,"z":true,"a":false,"escaped":"quote \" back \\ slash \/ line \n hex \u0041 braces { [ : , ] }","unicode":"café 🚀 日本語","emptyObj":{  },"emptyArr":[  ],"nested":[[],[{}]]}"#
        let clip = sampleClip(preview: raw)
        let payload = Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(raw.utf8)]])

        let pretty = try XCTUnwrap(ClipTransform.apply(.prettyJSON, to: payload, clip: clip))
        XCTAssertTrue(pretty.contains(#""price": 1.10"#))
        XCTAssertTrue(pretty.contains(#""sci": 1e2"#))
        XCTAssertTrue(pretty.contains(#""longDec": 0.123456789012345678901234567890"#))
        XCTAssertTrue(pretty.contains(#""bigInt": 9007199254740993"#))
        XCTAssertEqual(pretty.components(separatedBy: #""dup":"#).count - 1, 2)
        let zRange = try XCTUnwrap(pretty.range(of: #""z": true"#))
        let aRange = try XCTUnwrap(pretty.range(of: #""a": false"#))
        XCTAssertLessThan(zRange.lowerBound, aRange.lowerBound)
        XCTAssertTrue(pretty.contains(#""escaped": "quote \" back \\ slash \/ line \n hex \u0041 braces { [ : , ] }""#))
        XCTAssertTrue(pretty.contains(#""unicode": "café 🚀 日本語""#))
        XCTAssertTrue(pretty.contains(#""emptyObj": {}"#))
        XCTAssertTrue(pretty.contains(#""emptyArr": []"#))
        XCTAssertTrue(pretty.contains("\"nested\": [\n    [],\n    [\n      {}\n    ]\n  ]"))

        let minified = try XCTUnwrap(ClipTransform.apply(.minifyJSON, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data(pretty.utf8)]]), clip: clip))
        let expectedMinified = #"{"price":1.10,"sci":1e2,"longDec":0.123456789012345678901234567890,"bigInt":9007199254740993,"dup":1,"dup":2,"z":true,"a":false,"escaped":"quote \" back \\ slash \/ line \n hex \u0041 braces { [ : , ] }","unicode":"café 🚀 日本語","emptyObj":{},"emptyArr":[],"nested":[[],[{}]]}"#
        XCTAssertEqual(minified, expectedMinified)

        XCTAssertEqual(ClipTransform.apply(.prettyJSON, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("{ \n }".utf8)]]), clip: clip), "{}")
        XCTAssertEqual(ClipTransform.apply(.minifyJSON, to: Payload(items: [[NSPasteboard.PasteboardType.string.rawValue: Data("[ \t\n ]".utf8)]]), clip: clip), "[]")
        XCTAssertFalse(ClipTransform.available(for: .text, text: "{}").contains(.prettyJSON))
        XCTAssertFalse(ClipTransform.available(for: .text, text: "[]").contains(.minifyJSON))
    }

    @MainActor
    func testMenuDiscoveryUsesCompletePayloadAndSkipsClosedMenus() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let input = "[" + (1...10_000).reversed().map(String.init).joined(separator: ",\n") + "]"
        let clip = try fixture.copy(input)
        XCTAssertEqual(clip.preview.count, 32_768)
        let shelf = HistorySplitView(store: store)
        measureFrames(shelf, size: CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight), scheme: .light)
        XCTAssertNil(store.transformCache)
        let clock = ContinuousClock()
        let cold = clock.measure {
            let actions = store.menuTransforms(for: clip)
            XCTAssertTrue(actions.contains(.prettyJSON))
            XCTAssertTrue(actions.contains(.minifyJSON))
            XCTAssertTrue(actions.contains(.sortLines))
        }
        XCTAssertEqual(store.transformCache?.storageID, clip.storageID)
        let warm = clock.measure {
            for _ in 0..<100 { XCTAssertTrue(store.menuTransforms(for: clip).contains(.prettyJSON)) }
        }
        print("10,000 lines, first menu \(cold), 100 cached lookups \(warm)")

        let key = NSPasteboard.PasteboardType.string.rawValue
        let payload = Payload(items: [[key: Data("{}".utf8)], [key: Data("another line".utf8)]])
        XCTAssertTrue(Clipboard.write(payload, to: fixture.board))
        store.capture(source: nil)
        let multi = try XCTUnwrap(store.history.clips.first)
        XCTAssertEqual(multi.preview, "{}")
        let actions = store.menuTransforms(for: multi)
        XCTAssertFalse(actions.contains(.prettyJSON))
        XCTAssertTrue(actions.contains(.singleLine))
        store.protect(multi)
        XCTAssertTrue(store.menuTransforms(for: multi).isEmpty)

        let oversizedText = String(repeating: "a", count: ClipTransform.maxDiscoveryBytes + 1)
        XCTAssertTrue(ClipTransform.available(for: .text, text: oversizedText).isEmpty)
        let oversizedClip = try fixture.copy(oversizedText)
        XCTAssertTrue(store.menuTransforms(for: oversizedClip).isEmpty)
        XCTAssertNil(store.transformCache)
    }

    @MainActor
    func testRowActionMenuAnchorHitTestingAndLazyBuild() throws {
        let app = NSApplication.shared
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.destinationName = "Notes"
        let link = try fixture.copy("https://example.com/guide?utm_source=mail&id=7")
        let json = try fixture.copy(#"{"b": 2, "a": 1}"#)

        let frames = FrameStore()
        let size = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
        let shelf = HistorySplitView(store: store, canPaste: { true }, frameStore: frames)
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView: shelf.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        window.layoutIfNeeded()

        XCTAssertNil(store.transformCache)

        let linkFrame = try XCTUnwrap(frames.frames["row.\(link.id.uuidString)"])
        let jsonFrame = try XCTUnwrap(frames.frames["row.\(json.id.uuidString)"])

        func windowPoint(for frame: CGRect) -> NSPoint {
            NSPoint(x: frame.midX, y: size.height - frame.midY)
        }

        func superviewPoint(for frame: CGRect) -> NSPoint {
            let local = NSPoint(x: frame.midX, y: host.isFlipped ? frame.midY : size.height - frame.midY)
            return host.convert(local, to: host.superview)
        }

        func setCurrentEvent(_ type: NSEvent.EventType, at point: NSPoint, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            ))
            app.postEvent(event, atStart: true)
            return try XCTUnwrap(app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true))
        }

        _ = try setCurrentEvent(.leftMouseDown, at: windowPoint(for: linkFrame))
        let plainHit = host.hitTest(superviewPoint(for: linkFrame))
        XCTAssertNotNil(plainHit)
        XCTAssertFalse(plainHit is ActionMenuAnchor.Anchor)
        XCTAssertNil(store.transformCache)

        let rightEvent = try setCurrentEvent(.rightMouseDown, at: windowPoint(for: linkFrame))
        let linkAnchor = try XCTUnwrap(host.hitTest(superviewPoint(for: linkFrame)) as? ActionMenuAnchor.Anchor)
        XCTAssertNil(store.transformCache)
        let linkMenu = try XCTUnwrap(linkAnchor.menu(for: rightEvent))
        XCTAssertEqual(store.transformCache?.storageID, link.storageID)
        let linkTitles = linkMenu.items.map(\.title)
        XCTAssertTrue(linkTitles.contains("Paste into Notes"))
        XCTAssertTrue(linkTitles.contains("Open Link"))
        XCTAssertTrue(linkTitles.contains("Paste Clean Link"))
        XCTAssertTrue(linkTitles.contains("Paste as Markdown Link"))

        let controlEvent = try setCurrentEvent(.leftMouseDown, at: windowPoint(for: jsonFrame), modifiers: [.control])
        let jsonAnchor = try XCTUnwrap(host.hitTest(superviewPoint(for: jsonFrame)) as? ActionMenuAnchor.Anchor)
        XCTAssertEqual(store.transformCache?.storageID, link.storageID)
        let jsonMenu = try XCTUnwrap(jsonAnchor.menu(for: controlEvent))
        XCTAssertEqual(store.transformCache?.storageID, json.storageID)
        let transformItem = try XCTUnwrap(jsonMenu.items.first { $0.title == "Transform" })
        let transformTitles = transformItem.submenu?.items.map(\.title) ?? []
        XCTAssertTrue(transformTitles.contains("Format JSON"))
        XCTAssertTrue(transformTitles.contains("Minify JSON"))

        _ = try setCurrentEvent(.leftMouseDown, at: windowPoint(for: jsonFrame))
        let plainAfterHit = host.hitTest(superviewPoint(for: jsonFrame))
        XCTAssertNotNil(plainAfterHit)
        XCTAssertFalse(plainAfterHit is ActionMenuAnchor.Anchor)
    }

    @MainActor
    func testRowExposesSystemShowMenuAccessibilityAction() throws {
        let app = NSApplication.shared
        let previousEnhanced = app.value(forKey: "accessibilityEnhancedUserInterface")
        app.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        defer { app.setValue(previousEnhanced, forKey: "accessibilityEnhancedUserInterface") }

        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let first = try fixture.copy("https://example.com/guide?utm_source=mail&id=7")
        _ = try fixture.copy("Newer clip")

        let size = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
        let shelf = HistorySplitView(store: store, canPaste: { true })
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView: shelf.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer {
            store.actionMenuOpen = false
            window.close()
        }
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        window.layoutIfNeeded()

        func findNode(in object: Any, identifier: String) -> AnyObject? {
            let node = object as AnyObject
            if (node.accessibilityIdentifier?() as String?) == identifier { return node }
            for child in (node.accessibilityChildren?() ?? []) {
                if let match = findNode(in: child, identifier: identifier) { return match }
            }
            return nil
        }

        let targetID = "row.\(first.id.uuidString)"
        let rowNode = try XCTUnwrap(findNode(in: host, identifier: targetID))
        let selector = #selector(NSAccessibilityProtocol.accessibilityPerformShowMenu)
        XCTAssertEqual(rowNode.isAccessibilitySelectorAllowed?(selector), true)
        XCTAssertFalse(store.actionMenuOpen)
        XCTAssertNotEqual(store.selection, first.id)
        XCTAssertEqual(rowNode.accessibilityPerformShowMenu?(), true)
        XCTAssertEqual(store.selection, first.id)
        XCTAssertTrue(store.actionMenuOpen)
    }

    @MainActor
    func testPrivateVerificationMessageUsesWholePlainTextForOptionReturn() async throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let message = "Your verification code is 123 456 789."
        let clip = try fixture.copy(message)
        XCTAssertTrue(clip.isPrivate)
        XCTAssertEqual(clip.privateKind, .verificationCode)
        let alternate = try XCTUnwrap(clip.alternateTransform)
        XCTAssertEqual(alternate, .plainText)
        XCTAssertTrue(store.menuTransforms(for: clip).isEmpty)
        XCTAssertNil(store.previewPayload(clip))
        XCTAssertNil(store.linkURL(for: clip))
        XCTAssertFalse(clip.canOpenExternally)

        fixture.board.clearContents()
        fixture.board.setString("Preserved", forType: .string)
        XCTAssertFalse(store.restore(clip, transform: alternate, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), "Preserved")

        let grant = await store.authorize(clip, reason: "Test")
        XCTAssertTrue(store.restore(clip, grant: grant, transform: alternate, authorizeFile: { _ in nil }))
        XCTAssertEqual(fixture.board.string(forType: .string), message)
        XCTAssertTrue(fixture.board.types?.contains(Clipboard.concealedType) == true)
        XCTAssertFalse(store.restore(clip, grant: grant, transform: alternate, authorizeFile: { _ in nil }))

        store.lockPrivateClips()
        XCTAssertNil(fixture.board.string(forType: .string))

        let verifyGrant = await store.authorize(clip, reason: "Verify")
        let stored = try fixture.library.payload(for: clip.id, grant: verifyGrant)
        XCTAssertEqual(Clipboard.plainText(stored), message)
    }

    @MainActor
    func testPrivateVerificationMessageMenuHasNoEmptySections() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        store.destinationName = "Notes"
        let clip = try fixture.copy("Your verification code is 842119.")
        XCTAssertEqual(clip.privateKind, .verificationCode)

        let size = CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: HistorySplitView(store: store, canPaste: { true }).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        window.layoutIfNeeded()

        func rowAnchor(in view: NSView) -> ActionMenuAnchor.Anchor? {
            if let anchor = view as? ActionMenuAnchor.Anchor, anchor.rowActions != nil { return anchor }
            return view.subviews.lazy.compactMap { rowAnchor(in: $0) }.first
        }

        let anchor = try XCTUnwrap(rowAnchor(in: host))
        let menu = anchor.makeMenu(try XCTUnwrap(anchor.rowActions)())
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }, [
            "Paste into Notes", "Copy Clip", "Paste as Plain Text", "Add to Paste Stack",
            "-", store.expanded ? "Collapse Preview" : "Preview", "Rename Clip…", "Reveal Temporarily", "Remove Protection…", "Lock Private Clips",
            "-", "Add to Favorites", "Pinboards",
            "-", "Delete Everywhere"
        ])
        XCTAssertTrue(menu.items.allSatisfy { $0.isSeparatorItem || $0.isEnabled })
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
    func testLinkRequiresReadablePayloadEvenWhenTheMenuWasCached() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let link = try fixture.copy("https://example.com/document")
        XCTAssertTrue(fixture.store.menuTransforms(for: link).contains(.markdownLink))
        try FileManager.default.removeItem(at: fixture.folder.appendingPathComponent(link.storageID.uuidString + ".clip"))
        XCTAssertNil(fixture.store.linkURL(for: link))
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
        var stale = link
        stale.payloadID = UUID()
        XCTAssertNil(store.linkURL(for: stale))
        XCTAssertTrue(store.menuTransforms(for: link).contains(.cleanLink))
        store.protect(link)
        XCTAssertNil(store.linkURL(for: link))
        XCTAssertTrue(store.menuTransforms(for: link).isEmpty)
        XCTAssertNil(store.transformCache)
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

        let moved = fileA.deletingLastPathComponent().appendingPathComponent("renamed.txt")
        try FileManager.default.moveItem(at: fileA, to: moved)
        XCTAssertEqual(store.existingFileURLs(for: filesClip).map(\.lastPathComponent), ["renamed.txt", "beta.txt"])
        XCTAssertTrue(store.restore(filesClip, transform: .filePath, authorizeFile: { _ in nil }))
        let resolvedPaths = store.existingFileURLs(for: filesClip).map(\.path)
        XCTAssertEqual(fixture.board.string(forType: .string), resolvedPaths.joined(separator: "\n"))
        try FileManager.default.removeItem(at: fileB)
        XCTAssertEqual(store.existingFileURLs(for: filesClip).map(\.lastPathComponent), ["renamed.txt"])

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
        XCTAssertEqual(otpActions.map(\.title), ["Paste as Plain Text"])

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
        let linkActions = ClipActionBuilder.transformActions(for: linkClip, canInsert: true, available: ClipTransform.available(for: .link, text: linkClip.preview), transform: { _ in }, openItem: {})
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
        let colorActions = ClipActionBuilder.transformActions(for: colorClip, canInsert: false, available: ClipTransform.available(for: .color, text: colorClip.preview), transform: { _ in }, openItem: {})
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
        let invoice = VStack(alignment: .leading, spacing: 18) {
            Text("Invoice #4092").font(.system(size: 32, weight: .semibold))
            Divider()
            HStack { Text("Design review"); Spacer(); Text("$240.00").monospacedDigit() }
                .font(.system(size: 22))
        }
        .foregroundStyle(.black)
        .padding(32)
        .frame(width: 420, height: 200)
        .background(.white)
        let invoiceRep = try renderCard(invoice, size: CGSize(width: 420, height: 200))
        let png = try XCTUnwrap(invoiceRep.representation(using: .png, properties: [:]))
        XCTAssertTrue(Clipboard.write(Payload(items: [["public.png": png]]), to: fixture.board))
        store.capture(source: nil)
        let capturedImage = try XCTUnwrap(store.history.clips.first)
        await store.recognitionTask?.value
        if store.history.clips.first?.hasRecognizedText != true {
            store.indexRecognizedText("Invoice #4092", for: capturedImage.storageID)
        }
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
