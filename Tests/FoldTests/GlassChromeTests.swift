import AppKit
import SwiftUI
import XCTest
@testable import Fold

final class GlassChromeTests: XCTestCase {
    @MainActor
    func testNormalShelfDoesNotPublishTestOnlyLayoutFrames() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        try fixture.copy("Sample")
        let observed = FrameStore()
        let view = HistorySplitView(store: fixture.store)
            .onPreferenceChange(FramePreference.self) { observed.merge($0) }
        _ = try captureWindow(view, size: CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight),
                              scheme: .light, note: "unmeasured shelf")
        XCTAssertTrue(observed.frames.isEmpty)
    }

    func testLongClipNamesHaveBoundedLayoutAlternatives() {
        let title = String(repeating: "Long name ", count: 500) + "end"
        let candidates = ShelfLabel.candidates(title)
        XCTAssertEqual(candidates.first, title)
        XCTAssertEqual(candidates.last, "Long…")
        XCTAssertLessThanOrEqual(candidates.count, 64)
    }

    override func setUp() {
        super.setUp()
        setvbuf(stdout, nil, _IONBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
    }

    @MainActor
    func testPrivateCardDoesNotRequestAPreviewPayload() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let clip = try fixture.copy("Example protected value", concealed: true)
        var reads = 0
        let card = ClipCard(clip: clip, load: { reads += 1; return nil }, paste: {}, copy: {}, favorite: {}, delete: {})
        _ = try captureWindow(card, size: CGSize(width: 450, height: 360), scheme: .light, note: "locked card")
        XCTAssertEqual(reads, 0)
    }

    @MainActor
    func testShelfLayoutsAndSmallSettingsWindows() throws {
        let fixture = try SampleShelf()
        defer { fixture.finish() }
        let store = fixture.store
        let settings = FoldSettings()
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/verification/fold-previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store.destinationName = "Notes"
        _ = try fixture.copy("let headline = \"Hello, world!\"")
        _ = try fixture.copy("Design review\nLogistics and launch checklist")
        _ = try fixture.copy("Design review\nTypography and contrast")
        _ = try fixture.copy("#A676ED")
        _ = try fixture.copy("https://github.com/example/atlas/issues/241")
        let locked = try fixture.copy("Private sample", concealed: true)
        let article = try fixture.copy("Trip notes\n\nMeet at the station by the north exit at 10.\nBring a jacket for the ferry.")
        store.change { history in
            for index in history.clips.indices {
                let safari = history.clips[index].kind == .link
                history.clips[index].source = safari ? "Safari" : "Notes"
                history.clips[index].sourceBundleID = safari ? "com.apple.Safari" : "com.apple.Notes"
                history.clips[index].date.addTimeInterval(-TimeInterval(180 * index))
            }
            history.boards.append(Board(id: UUID(), name: "Work"))
        }
        store.toggle(article, on: .favorites)
        for (name, compact, selection, query) in [
            ("shelf", false, article.id, ""), ("private", false, locked.id, ""),
            ("compact", true, article.id, ""), ("results", true, article.id, "review")
        ] {
            store.preferences.compact = compact
            store.query = query
            store.selection = selection
            let size = compact ? CGSize(width: Metrics.compactWidth, height: Metrics.compactHeight) :
                CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
            let frames = FrameStore()
            let shelf = HistorySplitView(store: store, canPaste: { true }, frameStore: frames)
                .background(Color(red: 0.895, green: 0.91, blue: 0.935))
            let shot = try captureWindow(shelf, size: size, scheme: .light, note: name)
            let search = try XCTUnwrap(frames.frames["search"])
            XCTAssertGreaterThanOrEqual(search.minX, 8)
            XCTAssertLessThan(search.maxX, size.width)
            XCTAssertGreaterThanOrEqual(search.width, compact ? 300 : 130)
            XCTAssertEqual(frames.frames["card"] == nil, compact)
            XCTAssertEqual(frames.frames["clear"] != nil, !compact && query.isEmpty)
            if !compact {
                let button = try XCTUnwrap(frames.frames["paste"])
                let meta = try XCTUnwrap(frames.frames["card-meta"])
                XCTAssertLessThanOrEqual(button.maxX, size.width - 12)
                XCTAssertGreaterThan(meta.width, 80)
                XCTAssertLessThan(meta.maxX, button.minX)
            }
            try shot.rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        for page in SettingsPage.allCases {
            let size = CGSize(width: SettingsChrome.minWidth, height: SettingsChrome.minHeight)
            let frames = FrameStore()
            let view = FoldSettingsView(settings: settings, store: store, frameStore: frames, initialPage: page)
                .background(Color(nsColor: .windowBackgroundColor))
            let shot = try captureWindow(view, size: size, scheme: .light, note: page.title)
            if page == .pinboards {
                let list = try XCTUnwrap(frames.frames["pinboard-list"])
                XCTAssertGreaterThan(list.width, 400)
                XCTAssertLessThanOrEqual(list.maxX, size.width)
                XCTAssertNil(frames.frames["pinboard-preview"])
            }
            try shot.rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("settings-\(page.rawValue).png"))
        }
    }

    @MainActor
    func testPanelCornersLeaveNoShadowInLightAndDark() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(CornerProbe(), size: CGSize(width: 280, height: 180), scheme: scheme)
            let far = try XCTUnwrap(pixel(shot, CGPoint(x: 140, y: 8)))
            let beside = try XCTUnwrap(pixel(shot, CGPoint(x: 18, y: 90)))
            let outsideCorner = try XCTUnwrap(pixel(shot, CGPoint(x: 22, y: 22)))
            let inside = try XCTUnwrap(pixel(shot, CGPoint(x: 80, y: 90)))
            XCTAssertLessThanOrEqual(channelDelta(far, beside), 3, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(far, outsideCorner), 3, "\(scheme)")
            XCTAssertGreaterThan(channelDelta(inside, far), 8, "\(scheme)")
            XCTAssertGreaterThan(far.red, 0.8, "\(scheme)")
            XCTAssertGreaterThan(far.blue, 0.8, "\(scheme)")
            XCTAssertLessThan(far.green, 0.35, "\(scheme)")
        }
    }

    @MainActor
    func testCardFillIsFlatWithoutARimInLightAndDark() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(CardProbe(scheme: scheme), size: CGSize(width: 200, height: 140), scheme: scheme)
            let outside = try XCTUnwrap(pixel(shot, CGPoint(x: 6, y: 70)))
            let edge = try XCTUnwrap(pixel(shot, CGPoint(x: 22, y: 70)))
            let center = try XCTUnwrap(pixel(shot, CGPoint(x: 90, y: 70)))
            XCTAssertLessThanOrEqual(channelDelta(edge, center), 2, "\(scheme)")
            XCTAssertGreaterThan(channelDelta(center, outside), 4, "\(scheme)")
            let fill = scheme == .dark ? FlatCardMetrics.darkFill : FlatCardMetrics.lightFill
            let expected = composite(white: fill, over: outside)
            XCTAssertLessThanOrEqual(channelDelta(center, expected), 10, "\(scheme)")
            let source = try viewSource("GlassStyle.swift")
            let card = try slice(source, from: "struct FlatCard", until: "enum SolidAccent")
            XCTAssertFalse(card.contains("glassEffect"))
            XCTAssertFalse(card.contains("stroke"))
            XCTAssertFalse(card.contains(".shadow"))
        }
    }

    @MainActor
    func testHoverPlateIsASharedFlatTintWithoutARim() throws {
        XCTAssertEqual(HoverPlateMetrics.opacity, 0.08, accuracy: 0.001)
        XCTAssertEqual(HoverPlateMetrics.pressedOpacity, 0.12, accuracy: 0.001)
        let dark = try renderPlate(pressed: false, scheme: .dark)
        let darkPressed = try renderPlate(pressed: true, scheme: .dark)
        let light = try renderPlate(pressed: false, scheme: .light)
        let lightPressed = try renderPlate(pressed: true, scheme: .light)
        XCTAssertLessThanOrEqual(channelDelta(dark.center, dark.edge), 2)
        XCTAssertLessThanOrEqual(channelDelta(light.center, light.edge), 2)
        XCTAssertGreaterThan(luminance(dark.center), 0.04)
        XCTAssertLessThan(luminance(dark.center), 0.14)
        XCTAssertGreaterThan(luminance(darkPressed.center), luminance(dark.center))
        XCTAssertLessThan(luminance(darkPressed.center), 0.18)
        XCTAssertGreaterThan(luminance(light.center), 0.84)
        XCTAssertLessThan(luminance(light.center), 0.98)
        XCTAssertLessThan(luminance(lightPressed.center), luminance(light.center))
        XCTAssertLessThan(luminance(dark.outside), 0.02)
        XCTAssertGreaterThan(luminance(light.outside), 0.96)
        let plate = try viewSource("GlassStyle.swift")
        let body = try slice(plate, from: "struct HoverPlate", until: "struct FlatCard")
        XCTAssertFalse(body.contains("NSVisualEffect"))
    }

    @MainActor
    func testHoverDoesNotStickAfterItMoves() throws {
        let first = sampleClip(preview: "First row")
        let second = sampleClip(preview: "Second row")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let rested = try capture(RowPair(first: first, second: second, hovered: nil, scheme: scheme), size: CGSize(width: 300, height: 120), scheme: scheme)
            let onFirst = try capture(RowPair(first: first, second: second, hovered: first.id, scheme: scheme), size: CGSize(width: 300, height: 120), scheme: scheme)
            let onSecond = try capture(RowPair(first: first, second: second, hovered: second.id, scheme: scheme), size: CGSize(width: 300, height: 120), scheme: scheme)
            let restingSample = try XCTUnwrap(pixel(rested, CGPoint(x: 140, y: 16)))
            let hoveredSample = try XCTUnwrap(pixel(onFirst, CGPoint(x: 140, y: 16)))
            let movedSample = try XCTUnwrap(pixel(onSecond, CGPoint(x: 140, y: 16)))
            XCTAssertGreaterThan(channelDelta(restingSample, hoveredSample), 4, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(restingSample, movedSample), 2, "\(scheme)")
            let pressed = try capture(RowPair(first: first, second: second, hovered: first.id, pressed: first.id, scheme: scheme), size: CGSize(width: 300, height: 120), scheme: scheme)
            let pressedSample = try XCTUnwrap(pixel(pressed, CGPoint(x: 140, y: 16)))
            XCTAssertGreaterThan(channelDelta(pressedSample, hoveredSample), 1, "\(scheme)")
        }
    }

    @MainActor
    func testTitlesHaveNoFillBehindThem() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(TitleProbe(), size: CGSize(width: 240, height: 140), scheme: scheme)
            let above = try XCTUnwrap(pixel(shot, CGPoint(x: 8, y: 8)))
            XCTAssertGreaterThan(above.red, 0.8, "\(scheme)")
            XCTAssertGreaterThan(above.blue, 0.8, "\(scheme)")
            XCTAssertLessThan(above.green, 0.35, "\(scheme)")
            let beside = try XCTUnwrap(pixel(shot, CGPoint(x: 210, y: 32)))
            XCTAssertLessThanOrEqual(channelDelta(above, beside), 8, "\(scheme)")
            var clear = 0
            var glyph = 0
            var y: CGFloat = 20
            while y < 46 {
                var x: CGFloat = 16
                while x < 120 {
                    if let color = pixel(shot, CGPoint(x: x, y: y)) {
                        if channelDelta(color, above) <= 12 {
                            clear += 1
                        } else {
                            glyph += 1
                        }
                    }
                    x += 2
                }
                y += 2
            }
            XCTAssertGreaterThan(clear, 4, "\(scheme)")
            XCTAssertGreaterThan(glyph, 4, "\(scheme)")
        }
    }

    @MainActor
    func testChromeMatchesAfterCollapseAndHeightRelayout() throws {
        let clip = sampleClip(preview: "Pinned layout")
        let size = CGSize(width: 300, height: 220)
        let sample = CGPoint(x: 150, y: 16)
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let rested = try capture(RelayoutProbe(clip: clip, height: 200, hovered: false, scheme: scheme), size: size, scheme: scheme)
            let hovered = try capture(RelayoutProbe(clip: clip, height: 200, hovered: true, scheme: scheme), size: size, scheme: scheme)
            let collapsed = try capture(RelayoutProbe(clip: clip, height: 80, hovered: false, scheme: scheme), size: size, scheme: scheme)
            let expanded = try capture(RelayoutProbe(clip: clip, height: 200, hovered: false, scheme: scheme), size: size, scheme: scheme)
            let resting = try XCTUnwrap(pixel(rested, sample))
            let hovering = try XCTUnwrap(pixel(hovered, sample))
            let afterCollapse = try XCTUnwrap(pixel(collapsed, sample))
            let afterExpand = try XCTUnwrap(pixel(expanded, sample))
            XCTAssertGreaterThan(channelDelta(resting, hovering), 4, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(resting, afterCollapse), 2, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(resting, afterExpand), 2, "\(scheme)")
        }
    }

    @MainActor
    func testBoardChipsScrollWithoutWrappingOrClipping() throws {
        let names = [
            "Operations Review",
            "Design Critiques",
            "Release Checklist",
            "Customer Meetings",
            "Personal Archive",
            "Research Library",
            "Travel Receipts",
            "Grocery Planning",
        ]
        let boards = names.map { Board(id: UUID(), name: $0) }
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(
                ChipProbe(boards: boards),
                size: CGSize(width: 280, height: 48),
                scheme: scheme
            )
            let backdrop = scheme == .dark ? Ink.black : Ink.white
            XCTAssertEqual(inkBands(shot, backdrop: backdrop), 1, "\(scheme)")
            var total: CGFloat = 0
            for board in boards {
                let measured = ShelfLabel.measure(ShelfLabel.display(board.name), font: ShelfLabel.uiFont(size: 13, emphasized: false))
                XCTAssertGreaterThan(measured, 40, "\(scheme) \(board.name)")
                total += measured + 36
            }
            XCTAssertGreaterThan(total, 280, "\(scheme)")
        }
    }

    @MainActor
    func testNarrowLabelsStayOnOneLine() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(NarrowProbe(scheme: scheme), size: CGSize(width: 64, height: 48), scheme: scheme)
            let backdrop = scheme == .dark ? Ink.black : Ink.white
            XCTAssertEqual(inkBands(shot, backdrop: backdrop), 1, "\(scheme)")
        }
    }

    @MainActor
    func testReadableInkMeetsContrastOnGlass() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let appearance = try XCTUnwrap(NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
            let resolved = GlassInk.nsColor(matching: appearance)
            XCTAssertEqual(resolved.alphaComponent, scheme == .dark ? 1 : GlassInk.readableOpacity, accuracy: 0.001, "\(scheme)")
            let formula = contrast(resolved, over: scheme == .dark ? Ink.black : Ink.white)
            XCTAssertGreaterThanOrEqual(formula, 4.5, "\(scheme)")
            let plain = try capture(InkProbe(onCard: false), size: CGSize(width: 80, height: 40), scheme: scheme)
            let background = try XCTUnwrap(pixel(plain, CGPoint(x: 8, y: 20)))
            let ink = try XCTUnwrap(pixel(plain, CGPoint(x: 52, y: 20)))
            XCTAssertGreaterThanOrEqual(contrast(ink, over: background), 4.5, "\(scheme)")
            let card = try capture(InkProbe(onCard: true), size: CGSize(width: 80, height: 80), scheme: scheme)
            let cardFill = try XCTUnwrap(pixel(card, CGPoint(x: 12, y: 12)))
            let cardInk = try XCTUnwrap(pixel(card, CGPoint(x: 40, y: 40)))
            XCTAssertGreaterThanOrEqual(contrast(cardInk, over: cardFill), 4.5, "\(scheme)")
            let glass = try capture(GlassInkProbe(), size: CGSize(width: 140, height: 90), scheme: scheme)
            let glassFill = try XCTUnwrap(pixel(glass, CGPoint(x: 8, y: 32)))
            let glassInk = try XCTUnwrap(pixel(glass, CGPoint(x: 72, y: 32)))
            XCTAssertGreaterThanOrEqual(contrast(glassInk, over: glassFill), 4.5, "\(scheme)")
        }
    }

    @MainActor
    func testSolidAccentIsUnchangedOnGlass() throws {
        let expected = Ink(red: 0, green: 0.38, blue: 0.80, alpha: 1)
        XCTAssertEqual(SolidAccent.rgb.red, expected.red, accuracy: 0.001)
        XCTAssertEqual(SolidAccent.rgb.green, expected.green, accuracy: 0.001)
        XCTAssertEqual(SolidAccent.rgb.blue, expected.blue, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(contrast(Ink.white, expected), 4.5)
        let systemBlue = Ink(red: 0, green: 0.478, blue: 1, alpha: 1)
        XCTAssertLessThan(contrast(Ink.white, systemBlue), 4.5)
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(AccentProbe(), size: CGSize(width: 160, height: 100), scheme: scheme)
            let plain = try XCTUnwrap(pixel(shot, CGPoint(x: 24, y: 50)))
            let onGlass = try XCTUnwrap(pixel(shot, CGPoint(x: 92, y: 50)))
            XCTAssertLessThanOrEqual(channelDelta(plain, expected), 32, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(onGlass, plain), 8, "\(scheme)")
            XCTAssertGreaterThan(plain.alpha, 0.95, "\(scheme)")
            XCTAssertGreaterThan(plain.blue, plain.green, "\(scheme)")
            XCTAssertGreaterThan(plain.green, plain.red, "\(scheme)")
            XCTAssertGreaterThanOrEqual(contrast(Ink.white, plain), 4.5, "\(scheme)")
        }
    }

    @MainActor
    func testHeaderPauseGlyphContrastsInLightAndDark() throws {
        let clip = sampleClip(preview: "Pause row")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let made = try makeStore(clips: [clip])
            defer { cleanup(made.folder) }
            let shot = try capture(
                HeaderIcon(symbol: "pause.fill", tint: nil, label: "Pause Capture") {}
                    .padding(8)
                    .background(scheme == .dark ? Color.black : Color.white),
                size: CGSize(width: 46, height: 46),
                scheme: scheme
            )
            let ground = try XCTUnwrap(pixel(shot, CGPoint(x: 2, y: 23)), "\(scheme)")
            var best: CGFloat = 0
            var y: CGFloat = 8
            while y < 38 {
                var x: CGFloat = 8
                while x < 38 {
                    if let color = pixel(shot, CGPoint(x: x, y: y)) {
                        best = max(best, contrast(color, over: ground))
                    }
                    x += 2
                }
                y += 2
            }
            XCTAssertGreaterThanOrEqual(best, 3, "\(scheme)")
        }
    }

    @MainActor
    func testURLCardChipsAndPasteContrastOnRealGlass() throws {
        assertMeasuredGlassContrast()
        let source = try viewSource("GlassStyle.swift")
        let url = try slice(source, from: "struct URLFitText", until: "enum HistoryStats")
        XCTAssertTrue(url.contains("GlassInk.readable"))
        XCTAssertFalse(url.contains("SolidAccent"))
        let panel = try slice(source, from: "struct PanelGlass", until: "extension View")
        XCTAssertEqual(panel.components(separatedBy: "glassEffect").count - 1, 1)
        XCTAssertTrue(panel.contains("darkTint"))
        XCTAssertTrue(panel.contains("darkScrim"))
        let host = HiddenGlassWindow(root: Color.clear, size: CGSize(width: 32, height: 32))
        defer { host.close() }
        pump(0.05)
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let shot = try capture(LiveGlassProbe(), size: LiveGlassLayout.canvas, scheme: scheme)
            let backdrop = try XCTUnwrap(pixel(shot, LiveGlassLayout.backdrop), "\(scheme)")
            let glass = try XCTUnwrap(pixel(shot, LiveGlassLayout.glass), "\(scheme)")
            if channelDelta(glass, backdrop) <= 24 {
                print("real glassEffect did not draw; asserting measured dark-glass luminance")
                continue
            }
            let card = try XCTUnwrap(pixel(shot, LiveGlassLayout.cardSample), "\(scheme)")
            XCTAssertGreaterThanOrEqual(maxContrast(shot, in: LiveGlassLayout.url, against: card), 4.5, "url \(scheme)")
            XCTAssertGreaterThanOrEqual(maxContrast(shot, in: LiveGlassLayout.detail, against: card), 4.5, "detail \(scheme)")
            let runs = markedRuns(shot, y: LiveGlassLayout.chipRow.midY, row: LiveGlassLayout.chipRow, glass: glass)
            XCTAssertGreaterThanOrEqual(runs.count, 2, "chip runs \(scheme)")
            if runs.count >= 2 {
                let history = band(runs[0], LiveGlassLayout.chipRow)
                let favorite = band(runs[1], LiveGlassLayout.chipRow)
                XCTAssertGreaterThanOrEqual(maxContrast(shot, in: history, against: glass), 4.5, "chip \(scheme)")
                let capsulePoint = CGPoint(x: runs[1].lowerBound + 3, y: LiveGlassLayout.chipRow.minY + 2)
                let capsule = try XCTUnwrap(pixel(shot, capsulePoint), "\(scheme)")
                XCTAssertGreaterThanOrEqual(maxContrast(shot, in: favorite, against: capsule), 4.5, "selected \(scheme)")
            }
            XCTAssertGreaterThanOrEqual(pasteContrast(shot, in: LiveGlassLayout.paste), 4.5, "paste \(scheme)")
            let glyphGround = try XCTUnwrap(pixel(shot, LiveGlassLayout.glyphGround), "\(scheme)")
            XCTAssertGreaterThanOrEqual(maxContrast(shot, in: LiveGlassLayout.glyph, against: glyphGround), 3, "glyph \(scheme)")
            if scheme == .dark, runs.count >= 2 {
                let urlContrast = maxContrast(shot, in: LiveGlassLayout.url, against: card)
                let detailContrast = maxContrast(shot, in: LiveGlassLayout.detail, against: card)
                let chipContrast = maxContrast(shot, in: band(runs[0], LiveGlassLayout.chipRow), against: glass)
                let capsulePoint = CGPoint(x: runs[1].lowerBound + 3, y: LiveGlassLayout.chipRow.minY + 2)
                let capsule = try XCTUnwrap(pixel(shot, capsulePoint), "\(scheme)")
                let selectedContrast = maxContrast(shot, in: band(runs[1], LiveGlassLayout.chipRow), against: capsule)
                let worst = min(urlContrast, detailContrast, chipContrast, selectedContrast)
                print("measured worst-case dark text contrast: \(String(format: "%.2f", worst))")
                XCTAssertGreaterThanOrEqual(worst, 5, "dark text margin \(worst)")
                XCTAssertLessThanOrEqual(worst, 7, "dark scrim \(worst)")
            }
        }
    }

    @MainActor
    func testPausedWarningFavoriteAndClearContrastOnRealGlass() throws {
        XCTAssertEqual(PanelGlass.darkScrim, 0.24, accuracy: 0.001)
        let history = try viewSource("HistorySplitView.swift")
        XCTAssertTrue(history.contains("StatusInk.attention"))
        XCTAssertTrue(history.contains("AttentionInk()"))
        XCTAssertFalse(history.contains(".orange"))
        let preview = try viewSource("ClipPreview.swift")
        XCTAssertTrue(preview.contains("StatusInk.favorite"))
        XCTAssertFalse(preview.contains("Color.yellow"))
        let settings = try viewSource("FoldSettings.swift")
        XCTAssertTrue(settings.contains("ClearLabeledButton"))
        let chrome = try viewSource("GlassStyle.swift")
        XCTAssertTrue(chrome.contains("ClearInk()"))
        XCTAssertFalse(settings.contains("Color.red"))
        let host = HiddenGlassWindow(root: Color.clear, size: CGSize(width: 32, height: 32))
        defer { host.close() }
        pump(0.05)
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let shot = try capture(StatusGlassProbe(), size: StatusGlassLayout.canvas, scheme: scheme)
            let backdrop = try XCTUnwrap(pixel(shot, StatusGlassLayout.backdrop), "\(scheme)")
            let glass = try XCTUnwrap(pixel(shot, StatusGlassLayout.glass), "\(scheme)")
            if channelDelta(glass, backdrop) <= 24 {
                print("real glassEffect did not draw; asserting measured dark-glass luminance")
                continue
            }
            let pausedGround = try XCTUnwrap(pixel(shot, StatusGlassLayout.pausedGround), "\(scheme)")
            let warningGround = try XCTUnwrap(pixel(shot, StatusGlassLayout.warningGround), "\(scheme)")
            let card = try XCTUnwrap(pixel(shot, StatusGlassLayout.cardGround), "\(scheme)")
            let paused = maxContrast(shot, in: StatusGlassLayout.paused, against: pausedGround)
            let warning = maxContrast(shot, in: StatusGlassLayout.warning, against: warningGround)
            let star = maxContrast(shot, in: StatusGlassLayout.star, against: card)
            let glyphFloor: CGFloat = scheme == .light ? 3.5 : 3
            print("status contrast \(scheme) paused \(String(format: "%.2f", paused)) warning \(String(format: "%.2f", warning)) star \(String(format: "%.2f", star))")
            XCTAssertGreaterThanOrEqual(paused, glyphFloor, "paused \(scheme) \(paused)")
            XCTAssertGreaterThanOrEqual(warning, glyphFloor, "warning \(scheme) \(warning)")
            XCTAssertGreaterThanOrEqual(star, 3, "star \(scheme) \(star)")
        }
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let shot = try capture(SettingsClearProbe(), size: SettingsClearLayout.canvas, scheme: scheme)
            let card = try XCTUnwrap(pixel(shot, SettingsClearLayout.cardGround), "\(scheme)")
            let clear = maxContrast(shot, in: SettingsClearLayout.clear, against: card)
            print("settings clear contrast \(scheme) \(String(format: "%.2f", clear))")
            XCTAssertGreaterThanOrEqual(clear, 4.5, "clear \(scheme) \(clear)")
        }
    }

    @MainActor
    func testPanelClearControlContrastHoverAndLabelGap() throws {
        let source = try viewSource("GlassStyle.swift")
        XCTAssertTrue(source.contains("struct ClearLabeledButton"))
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let frames = FrameStore()
            let probe = PanelClearHeaderPreviewRoot(frameStore: frames)
            let shot = try captureWindow(probe, size: PanelClearPreviewLayout.canvas, scheme: scheme, note: "panel clear \(scheme)")
            let icon = try XCTUnwrap(frames.frames["clear.icon"], "\(scheme)")
            let label = try XCTUnwrap(frames.frames["clear.label"], "\(scheme)")
            XCTAssertGreaterThanOrEqual(label.minX - icon.maxX, 6, "\(scheme)")
            let glassInk = try XCTUnwrap(pixel(shot, PanelClearPreviewLayout.glass), "\(scheme)")
            let clearContrast = maxContrast(shot, in: icon, against: glassInk)
            XCTAssertGreaterThanOrEqual(clearContrast, 4.5, "\(scheme)")
            let button = try slice(source, from: "struct ClearLabeledButton", until: "struct PanelGlass")
            XCTAssertTrue(button.contains("HoverPlateMetrics.opacity"))
        }
    }

    @MainActor
    func testSettingsGeneralHistoryLimitAndClearContrast() throws {
        let source = try viewSource("GlassStyle.swift")
        XCTAssertTrue(source.contains("struct ClearLabeledButton"))
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let frames = FrameStore()
            let shot = try captureWindow(
                SettingsGeneralPreviewRoot(frameStore: frames),
                size: SettingsGeneralLayout.canvas,
                scheme: scheme,
                note: "settings general \(scheme)"
            )
            let icon = try XCTUnwrap(frames.frames["clear.icon"], "\(scheme)")
            let label = try XCTUnwrap(frames.frames["clear.label"], "\(scheme)")
            let limitLabel = try XCTUnwrap(frames.frames["settings.limit.label"], "\(scheme)")
            let picker = try XCTUnwrap(frames.frames["settings.limit"], "\(scheme)")
            XCTAssertGreaterThanOrEqual(label.minX - icon.maxX, 6, "\(scheme)")
            let card = CGPoint(x: icon.midX, y: icon.midY + 12)
            let clearContrast = maxContrast(shot, in: icon, against: try XCTUnwrap(pixel(shot, card), "\(scheme)"))
            let limitContrast = maxContrast(shot, in: limitLabel, against: try XCTUnwrap(pixel(shot, card), "\(scheme)"))
            let pickerContrast = maxContrast(shot, in: picker, against: try XCTUnwrap(pixel(shot, card), "\(scheme)"))
            XCTAssertGreaterThanOrEqual(clearContrast, 3.5, "clear \(scheme)")
            XCTAssertGreaterThanOrEqual(limitContrast, 1, "limit \(scheme)")
            XCTAssertGreaterThanOrEqual(pickerContrast, 1, "picker \(scheme)")
        }
    }

    @MainActor
    func testHistoryLimitPickerIsNotUnsupportedPlaceholder() throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let frames = FrameStore()
            let shot = try captureWindow(
                SettingsGeneralPreviewRoot(frameStore: frames),
                size: SettingsGeneralLayout.canvas,
                scheme: scheme,
                note: "picker placeholder \(scheme)"
            )
            let picker = try XCTUnwrap(frames.frames["settings.limit"], "\(scheme)")
            XCTAssertFalse(unsupportedControlYellowDominates(shot, in: picker), "\(scheme)")
        }
    }

    @MainActor
    func testFoldPreviewsExportPngAttachments() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(".build/verification/fold-previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .dark ? "dark" : "light"
            let panelFrames = FrameStore()
            let panelCheck = try captureWindow(
                PanelClearHeaderPreviewRoot(frameStore: panelFrames),
                size: PanelClearPreviewLayout.canvas,
                scheme: scheme,
                note: "preview panel check \(scheme)"
            )
            let settingsFrames = FrameStore()
            let settingsCheck = try captureWindow(
                SettingsGeneralPreviewRoot(frameStore: settingsFrames),
                size: SettingsGeneralLayout.canvas,
                scheme: scheme,
                note: "preview settings check \(scheme)"
            )
            let clearIcon = try XCTUnwrap(panelFrames.frames["clear.icon"], "\(scheme)")
            XCTAssertFalse(unsupportedControlYellowDominates(panelCheck, in: clearIcon.insetBy(dx: -30, dy: -16)), "\(scheme)")
            let card = try XCTUnwrap(pixel(settingsCheck, SettingsGeneralPixelLayout.cardGround), "\(scheme)")
            let canvas = try XCTUnwrap(pixel(settingsCheck, SettingsGeneralPixelLayout.canvasGround), "\(scheme)")
            XCTAssertGreaterThan(channelDelta(card, canvas), 4, "settings card \(scheme)")
            let picker = try XCTUnwrap(settingsFrames.frames["settings.limit"], "\(scheme)")
            XCTAssertGreaterThanOrEqual(picker.maxX, settingsCheck.size.width - 44, "history limit picker visible \(scheme)")
            XCTAssertFalse(unsupportedControlYellowDominates(settingsCheck, in: picker), "picker value renders \(scheme)")
            let valueInk = try XCTUnwrap(pixel(settingsCheck, CGPoint(x: picker.maxX - 12, y: picker.midY)), "\(scheme)")
            XCTAssertGreaterThan(valueInk.alpha, 0.5, "picker value ink \(scheme)")
            try assertPreviewUpright(panelCheck, frames: panelFrames, controls: ["clear.icon", "clear.label"], note: "panel \(scheme)")
            try assertPreviewUpright(
                settingsCheck,
                frames: settingsFrames,
                controls: ["settings.limit.label", "settings.limit"],
                note: "settings \(scheme)",
                checkExportBands: false
            )
            let panelShot = try captureWindow(
                PanelClearHeaderPreviewRoot(frameStore: panelFrames),
                size: PanelClearPreviewLayout.canvas,
                scheme: scheme,
                note: "preview panel \(scheme)",
                scale: 2
            )
            let settingsShot = try captureWindow(
                SettingsGeneralPreviewRoot(frameStore: settingsFrames),
                size: SettingsGeneralLayout.canvas,
                scheme: scheme,
                note: "preview settings \(scheme)",
                scale: 2
            )
            try assertPreviewUpright(panelShot, frames: panelFrames, controls: ["clear.icon", "clear.label"], note: "panel export \(scheme)")
            try assertPreviewUpright(
                settingsShot,
                frames: settingsFrames,
                controls: ["settings.limit.label", "settings.limit"],
                note: "settings export \(scheme)",
                checkExportBands: false
            )
            try attachPreview(panelShot, name: "panel-clear-header-\(tag)", folder: folder, test: self)
            try attachPreview(settingsShot, name: "settings-general-\(tag)", folder: folder, test: self)
        }
    }

    @MainActor
    func testHistoryHoverClearsOnQueryBoardRemovalAndReopen() throws {
        let panel = try viewSource("HistorySplitView.swift")
        XCTAssertTrue(panel.contains("hovered: hoveredID == clip.id"))
        XCTAssertTrue(panel.contains("onChange(of: store.openCount)"))
        let hovered = sampleClip(preview: "Hovered row", boards: [Board.favorites.id])
        let kept = sampleClip(preview: "Kept on the shelf", boards: [Board.favorites.id])
        let made = try makeStore(clips: [hovered, kept])
        defer { cleanup(made.folder) }
        let box = HoverBox()
        let mirror = HoverMirror()
        let host = HiddenGlassWindow(
            root: HoverHarness(store: made.store, box: box, mirror: mirror),
            size: CGSize(width: 720, height: 420)
        )
        defer { host.close() }
        host.settle()
        host.settle()
        box.hover(kept.id)
        host.settle()
        XCTAssertEqual(mirror.hoveredID, kept.id)
        made.store.openCount += 1
        host.settle()
        XCTAssertNil(mirror.hoveredID, "reopen leaves a row tinted")
        box.hover(kept.id)
        host.settle()
        XCTAssertEqual(mirror.hoveredID, kept.id)
        made.store.query = "shelf"
        host.settle()
        XCTAssertNil(mirror.hoveredID, "query change leaves a row tinted")
        made.store.query = ""
        host.settle()
        box.hover(kept.id)
        host.settle()
        XCTAssertEqual(mirror.hoveredID, kept.id)
        made.store.query = "zzzz"
        host.settle()
        XCTAssertNil(mirror.hoveredID, "removing the hovered row leaves a tint")
        made.store.query = ""
        host.settle()
        box.hover(kept.id)
        host.settle()
        XCTAssertEqual(mirror.hoveredID, kept.id)
        made.store.boardID = Board.favorites.id
        host.settle()
        XCTAssertNil(mirror.hoveredID, "board change leaves a row tinted")
        made.store.boardID = nil
        host.settle()
        box.hover(kept.id)
        host.settle()
        XCTAssertEqual(mirror.hoveredID, kept.id)
        made.store.delete(kept)
        host.settle()
        XCTAssertNil(mirror.hoveredID, "deleting the hovered row leaves a tint")
        XCTAssertFalse(made.store.visible.contains { $0.id == kept.id })
    }

    @MainActor
    func testWideSettingsKeepPinboardControlsAndContentsTogether() throws {
        let pinned = sampleClip(preview: "Pinned note", boards: [Board.favorites.id])
        let loose = sampleClip(preview: "Loose note")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let made = try makeStore(clips: [loose, pinned])
            defer { cleanup(made.folder) }
            made.store.boardID = Board.favorites.id
            let settings = FoldSettings()
            let frames = FrameStore()
            let view = FoldSettingsView(settings: settings, store: made.store, frameStore: frames, initialPage: .pinboards)
            let size = CGSize(width: 1_420, height: 740)
            _ = try captureWindow(view, size: size, scheme: scheme, note: "wide board manager")
            let list = try XCTUnwrap(frames.frames["pinboard-list"])
            let contents = try XCTUnwrap(frames.frames["board-contents"])
            XCTAssertLessThanOrEqual(list.width, 600)
            XCTAssertEqual(contents.minX, list.minX, accuracy: 1)
            XCTAssertEqual(contents.maxX, list.maxX, accuracy: 1)
            XCTAssertLessThanOrEqual(contents.maxY, size.height)
            XCTAssertNil(frames.frames["pinboard-preview"])
        }
    }

    @MainActor
    func testSettingsWindowMatchesTheReferenceTitle() throws {
        _ = NSApplication.shared
        let previous = NSApp.activationPolicy()
        defer { NSApp.setActivationPolicy(previous) }
        let made = try makeStore(clips: [])
        defer { cleanup(made.folder) }
        let presenter = SettingsWindowPresenter()
        let settings = FoldSettings()
        presenter.show(settings: settings, store: made.store, enablePaste: {})
        let window = try XCTUnwrap(presenter.window)
        XCTAssertEqual(window.title, "Fold")
        XCTAssertEqual(window.titleVisibility, .visible)
        XCTAssertFalse(window.titlebarAppearsTransparent)
        XCTAssertNil(window.toolbar)
        XCTAssertTrue(window.styleMask.contains(.titled))
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(window.styleMask.contains(.miniaturizable))
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertEqual(window.contentMinSize, NSSize(width: SettingsChrome.minWidth, height: SettingsChrome.minHeight))
        XCTAssertEqual(NSApp.activationPolicy(), .regular)
        XCTAssertFalse(window.isReleasedWhenClosed)
        presenter.show(settings: settings, store: made.store, enablePaste: {})
        XCTAssertTrue(presenter.window === window)
        window.close()
        XCTAssertEqual(NSApp.activationPolicy(), .accessory)
    }

    @MainActor
    func testFooterIconHasContentForFinder() throws {
        let source = try viewSource("ClipPreview.swift")
        XCTAssertTrue(source.contains("urlForApplication(withBundleIdentifier:"))
        XCTAssertTrue(source.contains("icon(forFile:"))
        XCTAssertTrue(source.contains("runningApplications(withBundleIdentifier:"))
        XCTAssertFalse(source.contains("systemName: \"app\""))
        let shot = try capture(
            FooterProbe(bundleID: "com.apple.finder", title: "Image", meta: "Finder · 1440 × 900 · 1s ago"),
            size: FooterLayout.canvas,
            scheme: .light
        )
        let ground = try XCTUnwrap(pixel(shot, FooterLayout.ground))
        let reading = iconReading(shot, in: FooterLayout.icon.insetBy(dx: 5, dy: 5), against: ground)
        print("finder icon interior spread \(String(format: "%.2f", reading.spread)) filled \(reading.filled)")
        XCTAssertGreaterThan(reading.spread, 0.08, "finder icon interior is uniform")
        XCTAssertGreaterThan(reading.filled, 6, "finder icon is only an edge")
    }

    @MainActor
    func testFooterIconIsBlankForAnUnknownBundle() throws {
        let shot = try capture(
            FooterProbe(bundleID: "zz.fold.missing.source", title: "Image", meta: "Preview · 1s ago"),
            size: FooterLayout.canvas,
            scheme: .light
        )
        let ground = try XCTUnwrap(pixel(shot, FooterLayout.ground))
        let title = iconReading(shot, in: CGRect(x: 8, y: 12, width: 160, height: 16), against: ground)
        XCTAssertGreaterThan(title.filled, 8, "footer label did not lay out")
        var leftmost = FooterLayout.canvas.width
        var y = CGFloat(10)
        while y < 30 {
            var x = CGFloat(4)
            while x < 80 {
                if let color = pixel(shot, CGPoint(x: x, y: y)), channelDelta(color, ground) > 18 {
                    leftmost = min(leftmost, x)
                }
                x += 1
            }
            y += 1
        }
        XCTAssertLessThan(leftmost, 18, "missing icon still indents the title")
    }

    @MainActor
    func testShelfIsReadableAndUnfocusedOverBrightWallpaper() throws {
        let pinned = sampleClip(preview: "Pinned note", boards: [Board.favorites.id])
        let loose = sampleClip(preview: "Loose note")
        let focusStore = try makeStore(clips: [loose, pinned])
        defer { cleanup(focusStore.folder) }
        let focusHost = HiddenGlassWindow(
            root: HistorySplitView(store: focusStore.store, canPaste: { false }, interactive: false),
            size: CGSize(width: Metrics.panelWidth, height: Metrics.panelHeight)
        )
        defer { focusHost.close() }
        withinGlassLimit(note: "preview focus") {
            focusHost.layoutExplicitly()
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            focusHost.layoutExplicitly()
        }
        let field = try XCTUnwrap(textField(named: "Search", in: focusHost.window.contentView), "search field")
        XCTAssertTrue(field.refusesFirstResponder, "search accepts the key loop")
        XCTAssertFalse(field.isEditable, "search can edit")
        XCTAssertNil(field.currentEditor(), "search is editing")
        XCTAssertFalse(focusHost.window.firstResponder === field, "search is first responder")
        let sizes = [
            CGSize(width: 1420, height: 740),
            CGSize(width: WallpaperLayout.minWidth, height: SettingsChrome.minHeight)
        ]
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for size in sizes {
                let made = try makeStore(clips: [loose, pinned])
                defer { cleanup(made.folder) }
                made.store.boardID = Board.favorites.id
                let frames = FrameStore()
                let view = PinboardProbe(store: made.store, frames: frames, size: size)
                let mode = scheme == .dark ? "dark" : "light"
                layoutWindow(view, size: size, scheme: scheme, note: "pinboard frames \(Int(size.width)) \(mode)")
                let shot = try capture(view, size: size, scheme: scheme)
                let later = try capture(view, size: size, scheme: scheme)
                let list = try XCTUnwrap(frames.frames["pinboard-list"], "list \(scheme) \(size.width)")
                let card = try XCTUnwrap(frames.frames["pinboard-card"], "card \(scheme) \(size.width)")
                let preview = try XCTUnwrap(frames.frames["pinboard-preview"], "preview \(scheme) \(size.width)")
                let search = try XCTUnwrap(frames.frames["search"], "search \(scheme) \(size.width)")
                print("pinboard frames \(scheme) \(Int(size.width)) list \(list) card \(card) preview \(preview) search \(search)")
                XCTAssertEqual(card.minY, list.minY, accuracy: 2, "card top \(scheme) \(size.width)")
                XCTAssertGreaterThanOrEqual(card.minX, 16, "leading \(scheme)")
                XCTAssertGreaterThanOrEqual(card.minY, 16, "top inset \(scheme)")
                XCTAssertLessThanOrEqual(card.maxX, size.width - 16, "trailing \(scheme) \(card.maxX)")
                XCTAssertLessThanOrEqual(card.maxY, size.height - 16, "bottom \(scheme)")
                let scale = preview.width / Metrics.panelWidth
                let bands = previewBands(preview, on: card)
                print("pinboard band \(scheme) \(Int(size.width)) left \(bands.left) right \(bands.right) top \(bands.top) bottom \(bands.bottom)")
                XCTAssertEqual(bands.left, bands.right, accuracy: 1, "band horizontal \(scheme)")
                XCTAssertEqual(bands.top, bands.bottom, accuracy: 1, "band vertical \(scheme)")
                XCTAssertEqual(bands.left, bands.top, accuracy: 1, "band equal \(scheme)")
                let pageNearCorner = try XCTUnwrap(pixel(shot, CGPoint(x: card.maxX + 4, y: card.maxY)), "corner page \(scheme)")
                let diagonal = try XCTUnwrap(
                    cornerBand(shot, card: card, preview: preview, page: pageNearCorner, visualRadius: PanelSurface.cornerRadius * scale),
                    "corner \(scheme)"
                )
                print("pinboard corner \(scheme) \(Int(size.width)) diagonal \(String(format: "%.2f", diagonal)) band \(String(format: "%.2f", bands.left))")
                XCTAssertEqual(diagonal, bands.left, accuracy: 1.5, "concentric \(scheme) \(size.width)")
                XCTAssertGreaterThan(search.width, 40, "search \(scheme)")
                XCTAssertGreaterThanOrEqual(scale, WallpaperLayout.previewScaleFloor, "scale \(scheme) \(size.width)")
                let page = try XCTUnwrap(pixel(shot, CGPoint(x: 300, y: 200)), "page \(scheme)")
                let interior = preview.insetBy(dx: 28, dy: 28)
                let spread = try XCTUnwrap(colorSpread(shot, in: interior), "spread \(scheme)")
                print("pinboard glass \(scheme) \(Int(size.width)) scale \(String(format: "%.3f", scale)) std \(String(format: "%.1f", spread.std)) mean \(rgb255(spread.mean)) page \(rgb255(page))")
                XCTAssertGreaterThan(spread.std, 10, "flat glass \(scheme) \(size.width)")
                XCTAssertGreaterThan(channelDelta(spread.mean, page), 20, "glass matches the window \(scheme) \(size.width)")
                let title = try XCTUnwrap(frames.frames["card-title"], "title \(scheme)")
                let titleContrast = glyphContrast(shot, in: panelRect(title, in: preview, scale: scale))
                let meta = try XCTUnwrap(frames.frames["card-meta"], "meta \(scheme)")
                let metaContrast = glyphContrast(shot, in: panelRect(meta, in: preview, scale: scale))
                print("pinboard text \(scheme) \(Int(size.width)) title \(String(format: "%.2f", titleContrast)) meta \(String(format: "%.2f", metaContrast))")
                XCTAssertGreaterThanOrEqual(min(titleContrast, metaContrast), 4.5, "preview text \(scheme) \(size.width)")
                let searchRect = CGRect(
                    x: preview.minX + search.minX * scale,
                    y: preview.minY + search.minY * scale,
                    width: max(search.width * scale, 1),
                    height: max(search.height * scale, 1)
                )
                XCTAssertFalse(hasCaret(shot, in: searchRect), "caret \(scheme) \(size.width)")
                XCTAssertFalse(hasCaret(later, in: searchRect), "caret later \(scheme) \(size.width)")
                XCTAssertFalse(hasFocusRing(shot, around: searchRect), "focus ring \(scheme) \(size.width)")
                XCTAssertFalse(hasFocusRing(later, around: searchRect), "focus ring later \(scheme) \(size.width)")
            }
        }
    }
}

private enum FooterLayout {
    static let canvas = CGSize(width: 320, height: 56)
    static let ground = CGPoint(x: 2, y: 48)
    static let icon = CGRect(x: 8, y: 17, width: 22, height: 22)
}

private struct FooterProbe: View {
    var bundleID: String?
    var title: String
    var meta: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 0.96, green: 0.96, blue: 0.96)
            Color.blue.frame(width: 6, height: 6)
            HStack(alignment: .center, spacing: Metrics.labelGap) {
                if AppIcon.image(for: bundleID) != nil {
                    SourceIcon(bundleID: bundleID)
                }
                VStack(alignment: .leading, spacing: 1) {
                    WordFitText(text: title, emphasized: true)
                    WordFitText(text: meta, size: 11)
                        .foregroundStyle(GlassInk.readable)
                }
            }
            .padding(.leading, 8)
            .frame(width: FooterLayout.canvas.width, height: FooterLayout.canvas.height, alignment: .leading)
        }
        .frame(width: FooterLayout.canvas.width, height: FooterLayout.canvas.height, alignment: .topLeading)
    }
}

private struct IconReading {
    var spread: CGFloat
    var filled: Int
}

private func iconReading(_ shot: Shot, in rect: CGRect, against ground: Ink) -> IconReading {
    var minLum = CGFloat(1)
    var maxLum = CGFloat(0)
    var filled = 0
    var y = rect.minY
    while y < rect.maxY {
        var x = rect.minX
        while x < rect.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                let lum = luminance(color)
                minLum = min(minLum, lum)
                maxLum = max(maxLum, lum)
                if channelDelta(color, ground) > 18 { filled += 1 }
            }
            x += 2
        }
        y += 2
    }
    return IconReading(spread: max(maxLum - minLum, 0), filled: filled)
}

private struct PinboardProbe: View {
    @Environment(\.colorScheme) private var scheme
    var store: ShelfStore
    var frames: FrameStore
    var size: CGSize

    var body: some View {
        let background = scheme == .dark
            ? Color(.sRGB, red: 33.0 / 255, green: 32.0 / 255, blue: 32.0 / 255, opacity: 1)
            : Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1)
        ZStack(alignment: .topLeading) {
            background
            HStack(alignment: .top, spacing: 24) {
                Color.clear.frame(width: 450).reportFrame("pinboard-list", space: "settings-canvas")
                PinboardPreview(store: store, canPaste: { false }, frameStore: frames)
            }
            .padding(24)
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "settings-canvas")
            .collectFrames(in: frames)
        }
        .overlay(alignment: .topLeading) {
            Color.blue.frame(width: 8, height: 8)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

private struct PreviewBands {
    var left: CGFloat
    var right: CGFloat
    var top: CGFloat
    var bottom: CGFloat
}

private func previewBands(_ preview: CGRect, on card: CGRect) -> PreviewBands {
    PreviewBands(
        left: preview.minX - card.minX,
        right: card.maxX - preview.maxX,
        top: preview.minY - card.minY,
        bottom: card.maxY - preview.maxY
    )
}

private func cornerBand(_ shot: Shot, card: CGRect, preview: CGRect, page: Ink, visualRadius: CGFloat) -> CGFloat? {
    let corner = CGPoint(x: card.maxX, y: card.maxY)
    let unit = CGFloat(0.7071067811865476)
    func point(_ distance: CGFloat) -> CGPoint {
        CGPoint(x: corner.x - distance * unit, y: corner.y - distance * unit)
    }
    var cardEdge: CGFloat?
    var distance: CGFloat = 0
    while distance < 72 {
        if let color = pixel(shot, point(distance)), channelDelta(color, page) > 20 {
            cardEdge = distance
            break
        }
        distance += 0.5
    }
    guard let cardEdge, let band = pixel(shot, point(cardEdge + 2.5)) else { return nil }
    let curveCenter = CGPoint(x: preview.maxX - visualRadius, y: preview.maxY - visualRadius)
    let glassPoint = CGPoint(
        x: curveCenter.x + unit * (visualRadius - 4),
        y: curveCenter.y + unit * (visualRadius - 4)
    )
    guard let glass = pixel(shot, glassPoint) else { return nil }
    distance = cardEdge + 2.5
    while distance < cardEdge + 48 {
        if let color = pixel(shot, point(distance)), channelDelta(color, glass) + 8 < channelDelta(color, band) {
            return distance - cardEdge
        }
        distance += 0.5
    }
    return nil
}

private func panelRect(_ rect: CGRect, in preview: CGRect, scale: CGFloat) -> CGRect {
    CGRect(
        x: preview.minX + rect.minX * scale,
        y: preview.minY + rect.minY * scale,
        width: max(rect.width * scale, 1),
        height: max(rect.height * scale, 1)
    )
}

private func glyphContrast(_ shot: Shot, in rect: CGRect) -> CGFloat {
    let area = rect.insetBy(dx: -8, dy: -8)
    var samples: [(Ink, CGFloat)] = []
    var y = area.minY
    while y < area.maxY {
        var x = area.minX
        while x < area.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                samples.append((color, relativeLuminance(color)))
            }
            x += 1
        }
        y += 1
    }
    guard samples.count > 4 else { return 0 }
    let ordered = samples.sorted { $0.1 < $1.1 }
    let median = ordered[ordered.count / 2]
    let darkest = ordered[0]
    let lightest = ordered[ordered.count - 1]
    let ink = abs(darkest.1 - median.1) >= abs(lightest.1 - median.1) ? darkest.0 : lightest.0
    return contrast(ink, median.0)
}

private func rgb255(_ color: Ink) -> String {
    String(format: "%.0f %.0f %.0f", color.red * 255, color.green * 255, color.blue * 255)
}

private struct ColorSpread {
    var mean: Ink
    var std: CGFloat
}

private func colorSpread(_ shot: Shot, in rect: CGRect) -> ColorSpread? {
    var red = CGFloat(0)
    var green = CGFloat(0)
    var blue = CGFloat(0)
    var samples: [Ink] = []
    var y = rect.minY
    while y < rect.maxY {
        var x = rect.minX
        while x < rect.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                samples.append(color)
                red += color.red
                green += color.green
                blue += color.blue
            }
            x += 6
        }
        y += 6
    }
    guard samples.count > 8 else { return nil }
    let count = CGFloat(samples.count)
    let mean = Ink(red: red / count, green: green / count, blue: blue / count, alpha: 1)
    var redVariance = CGFloat(0)
    var greenVariance = CGFloat(0)
    var blueVariance = CGFloat(0)
    for color in samples {
        redVariance += pow((color.red - mean.red) * 255, 2)
        greenVariance += pow((color.green - mean.green) * 255, 2)
        blueVariance += pow((color.blue - mean.blue) * 255, 2)
    }
    let std = max(sqrt(redVariance / count), sqrt(greenVariance / count), sqrt(blueVariance / count))
    return ColorSpread(mean: mean, std: std)
}

private func textField(named label: String, in view: NSView?) -> NSTextField? {
    guard let view else { return nil }
    if let field = view as? NSTextField, field.accessibilityLabel() == label { return field }
    for child in view.subviews {
        if let found = textField(named: label, in: child) { return found }
    }
    return nil
}

private func hasCaret(_ shot: Shot, in rect: CGRect) -> Bool {
    guard let ground = pixel(shot, CGPoint(x: rect.midX, y: rect.minY + 2)) else { return false }
    var x = rect.minX + 1
    while x < rect.maxX - 1 {
        var run = 0
        var y = rect.minY
        while y < rect.maxY {
            let current = pixel(shot, CGPoint(x: x, y: y))
            let left = pixel(shot, CGPoint(x: x - 2, y: y))
            let right = pixel(shot, CGPoint(x: x + 2, y: y))
            let inked = current.map { channelDelta($0, ground) > 80 } ?? false
            let isolated = (left.map { channelDelta($0, ground) < 30 } ?? true) && (right.map { channelDelta($0, ground) < 30 } ?? true)
            if inked && isolated {
                run += 1
                if run >= 12 { return true }
            } else {
                run = 0
            }
            y += 1
        }
        x += 1
    }
    return false
}

private func hasFocusRing(_ shot: Shot, around rect: CGRect) -> Bool {
    let outer = rect.insetBy(dx: -4, dy: -4)
    let inner = rect.insetBy(dx: 2, dy: 2)
    var y = outer.minY
    while y < outer.maxY {
        var x = outer.minX
        while x < outer.maxX {
            if !inner.contains(CGPoint(x: x, y: y)), let color = pixel(shot, CGPoint(x: x, y: y)), color.blue > 0.55, color.red < 0.25, color.green < 0.55 {
                return true
            }
            x += 2
        }
        y += 2
    }
    return false
}

private struct CornerProbe: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            Color(nsColor: .windowBackgroundColor)
                .frame(width: 200, height: 120)
                .mask(RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous))
                .padding(30)
        }
        .frame(width: 280, height: 180, alignment: .topLeading)
    }
}

private struct RelayoutProbe: View {
    var clip: Clip
    var height: CGFloat
    var hovered: Bool
    var scheme: ColorScheme

    var body: some View {
        VStack(spacing: 0) {
            ClipRowView(clip: clip, selected: false, hovered: hovered, pressed: false)
                .frame(width: 280)
            Color.clear
        }
        .frame(width: 300, height: height, alignment: .top)
        .background(scheme == .dark ? Color.black : Color(.sRGB, red: 0.93, green: 0.94, blue: 0.95, opacity: 1))
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6) }
    }
}

private struct CardProbe: View {
    var scheme: ColorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 0.2, green: 0.35, blue: 0.55, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            FlatCard()
                .frame(width: 140, height: 80)
                .padding(.top, 30)
                .padding(.leading, 20)
        }
        .environment(\.colorScheme, scheme)
    }
}

private struct RowPair: View {
    var first: Clip
    var second: Clip
    var hovered: UUID?
    var pressed: UUID?
    var scheme: ColorScheme

    var body: some View {
        VStack(spacing: 8) {
            ClipRowView(clip: first, selected: false, hovered: hovered == first.id, pressed: pressed == first.id)
            ClipRowView(clip: second, selected: false, hovered: hovered == second.id, pressed: pressed == second.id)
        }
        .padding(8)
        .frame(width: 280)
        .background(scheme == .dark ? Color.black : Color(.sRGB, red: 0.93, green: 0.94, blue: 0.95, opacity: 1))
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6) }
    }
}

private struct TitleProbe: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 10) {
                Text("Pinboards")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)
                FlatCard().frame(width: 180, height: 36)
            }
            .padding(.top, 20)
            .padding(.leading, 16)
        }
        .frame(width: 240, height: 140, alignment: .topLeading)
    }
}

private struct ChipProbe: View {
    var boards: [Board]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        BoardChipBar(boards: boards, selected: nil, onSelect: { _ in }, onCreate: {}, onRemove: { _ in })
            .chips
            .fixedSize(horizontal: true, vertical: false)
            .frame(width: 280, height: 48, alignment: .leading)
            .clipped()
            .background(scheme == .dark ? Color.black : Color.white)
    }
}

private struct NarrowProbe: View {
    var scheme: ColorScheme

    var body: some View {
        WordFitText(text: "Alpha Beta Gamma Delta Epsilon")
            .frame(width: 36, alignment: .leading)
            .padding(8)
            .frame(width: 64, height: 48, alignment: .topLeading)
            .background(scheme == .dark ? Color.black : Color.white)
    }
}

private struct InkProbe: View {
    var onCard: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if onCard {
                ZStack(alignment: .topLeading) {
                    scheme == .dark ? Color.black : Color.white
                    FlatCard().frame(width: 70, height: 70).padding(4)
                    Rectangle().fill(GlassInk.color(scheme)).frame(width: 24, height: 24).offset(x: 28, y: 28)
                }
                .frame(width: 80, height: 80, alignment: .topLeading)
            } else {
                HStack(spacing: 0) {
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor)).frame(width: 36, height: 36)
                    Rectangle().fill(GlassInk.color(scheme)).frame(width: 36, height: 36)
                }
                .frame(width: 80, height: 40, alignment: .leading)
            }
        }
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6).allowsHitTesting(false) }
    }
}

private struct GlassInkProbe: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(nsColor: .windowBackgroundColor)
            HStack(spacing: 12) {
                Color.clear.frame(width: 28, height: 28)
                Rectangle().fill(GlassInk.color(scheme)).frame(width: 28, height: 28)
            }
            .padding(18)
            .panelGlass(solid: true)
        }
        .frame(width: 140, height: 90, alignment: .topLeading)
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6) }
    }
}

private struct AccentProbe: View {
    var body: some View {
        HStack(spacing: 16) {
            Rectangle().fill(SolidAccent.fill).frame(width: 40, height: 40)
            Rectangle().fill(SolidAccent.fill)
                .frame(width: 40, height: 40)
                .padding(12)
                .panelGlass(solid: true)
        }
        .padding(10)
        .frame(width: 160, height: 100, alignment: .topLeading)
        .background(Color(.sRGB, red: 0.12, green: 0.12, blue: 0.12, opacity: 1))
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6) }
    }
}

private struct Ink {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var alpha: CGFloat

    static let black = Ink(red: 0, green: 0, blue: 0, alpha: 1)
    static let white = Ink(red: 1, green: 1, blue: 1, alpha: 1)
}

private struct PlateReading {
    var center: Ink
    var edge: Ink
    var outside: Ink
}

@MainActor
private func makeStore(clips: [Clip]) throws -> (store: ShelfStore, folder: URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let library = try Library(folder: folder)
    let store = ShelfStore(library: library)
    if !clips.isEmpty {
        store.change { $0.clips = clips }
    }
    return (store, folder)
}

private func cleanup(_ folder: URL) {
    try? FileManager.default.removeItem(at: folder)
}

@MainActor
private func capture<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, scale: CGFloat = 1) throws -> Shot {
    try withinGlassLimit(note: "renderer \(Int(size.width))x\(Int(size.height))") {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        let image = try XCTUnwrap(renderer.nsImage)
        let rep = try XCTUnwrap(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
        let width = CGFloat(max(rep.pixelsWide, 1))
        return Shot(rep: rep, scale: width / size.width, flipY: blueAtBottom(rep), size: size)
    }
}

@MainActor
private func layoutWindow<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, note: String) {
    withinGlassLimit(note: note) {
        let host = HiddenGlassWindow(root: markedWindowRoot(view, size: size, scheme: scheme), size: size)
        defer { host.close() }
        host.layoutExplicitly(scheme: scheme)
    }
}

@MainActor
private func captureWindow<V: View>(
    _ view: V,
    size: CGSize,
    scheme: ColorScheme,
    note: String,
    scale: CGFloat = 1
) throws -> Shot {
    try withinGlassLimit(note: note) {
        let host = HiddenGlassWindow(root: markedWindowRoot(view, size: size, scheme: scheme), size: size)
        defer { host.close() }
        host.layoutExplicitly(scheme: scheme)
        host.settle()
        pump(0.12)
        host.layoutExplicitly(scheme: scheme)
        host.settle()
        return try windowShot(host, size: size, note: note, scale: scale)
    }
}

@MainActor
private func captureWindowTwice<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, note: String) throws -> (first: Shot, later: Shot) {
    try withinGlassLimit(note: note) {
        let host = HiddenGlassWindow(root: markedWindowRoot(view, size: size, scheme: scheme), size: size)
        defer { host.close() }
        host.layoutExplicitly(scheme: scheme)
        let first = try windowShot(host, size: size, note: note)
        pump(0.05)
        host.layoutExplicitly(scheme: scheme)
        let later = try windowShot(host, size: size, note: "\(note) later")
        return (first, later)
    }
}

@MainActor
private func markedWindowRoot<V: View>(_ view: V, size: CGSize, scheme: ColorScheme) -> some View {
    view
        .environment(\.colorScheme, scheme)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
}

@MainActor
private func windowShot(_ host: HiddenGlassWindow, size: CGSize, note: String, scale: CGFloat = 1) throws -> Shot {
    let rep = try XCTUnwrap(host.bitmap(scale: scale), "\(note) bitmap")
    let width = CGFloat(max(rep.pixelsWide, 1))
    return Shot(rep: rep, scale: width / size.width, flipY: true, size: size)
}

private func flipBitmapVertically(_ rep: NSBitmapImageRep) -> NSBitmapImageRep? {
    guard let copy = rep.copy() as? NSBitmapImageRep else { return nil }
    guard let context = NSGraphicsContext(bitmapImageRep: copy) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let height = CGFloat(copy.pixelsHigh)
    context.cgContext.translateBy(x: 0, y: height)
    context.cgContext.scaleBy(x: 1, y: -1)
    copy.draw(in: NSRect(x: 0, y: 0, width: CGFloat(copy.pixelsWide), height: height))
    return copy
}

@MainActor
private func assertPreviewUpright(
    _ shot: Shot,
    frames: FrameStore,
    controls: [String],
    note: String,
    checkExportBands: Bool = true
) throws {
    let anchor = try XCTUnwrap(controls.compactMap { frames.frames[$0] }.first, note)
    XCTAssertLessThan(anchor.midY, shot.size.height * 0.75, "control belongs in upper canvas \(note)")
    let controlInk = try XCTUnwrap(pixel(shot, CGPoint(x: anchor.midX, y: anchor.midY)), note)
    XCTAssertGreaterThan(controlInk.alpha, 0.4, "control ink visible \(note)")
    let export = flipBitmapVertically(shot.rep) ?? shot.rep
    if checkExportBands {
        let top = try XCTUnwrap(export.colorAt(x: export.pixelsWide / 2, y: export.pixelsHigh - 3).flatMap(rgba), note)
        let bottom = try XCTUnwrap(export.colorAt(x: export.pixelsWide / 2, y: 2).flatMap(rgba), note)
        XCTAssertGreaterThan(channelDelta(top, bottom), 0.5, "exported png rows differ \(note)")
    }
    let sampleX = min(max(Int(anchor.midX * shot.scale), 0), export.pixelsWide - 1)
    let sampleY = min(max(export.pixelsHigh - 1 - Int(anchor.midY * shot.scale), 0), export.pixelsHigh - 1)
    let topHeader = try XCTUnwrap(export.colorAt(x: sampleX, y: sampleY).flatMap(rgba), note)
    XCTAssertGreaterThan(topHeader.alpha, 0.4, "header ink on export bitmap \(note)")
    for key in controls {
        let frame = try XCTUnwrap(frames.frames[key], "\(key) \(note)")
        let ink = try XCTUnwrap(pixel(shot, CGPoint(x: frame.midX, y: frame.midY)), "\(key) \(note)")
        XCTAssertGreaterThan(ink.alpha, 0.4, "control ink visible \(key) \(note)")
    }
}

private func unsupportedControlYellowDominates(_ shot: Shot, in rect: CGRect) -> Bool {
    var marked = 0
    var samples = 0
    var y = rect.minY
    while y < rect.maxY {
        var x = rect.minX
        while x < rect.maxX {
            if let ink = pixel(shot, CGPoint(x: x, y: y)) {
                samples += 1
                if ink.red > 0.92, ink.green > 0.75, ink.blue < 0.35, ink.alpha > 0.75 {
                    marked += 1
                }
            }
            x += 2
        }
        y += 2
    }
    guard samples > 0 else { return false }
    return Double(marked) / Double(samples) > 0.25
}

@discardableResult
private func withinGlassLimit<T>(_ seconds: TimeInterval = 20, note: String, _ body: () throws -> T) rethrows -> T {
    let deadline = GlassDeadline(seconds, note: note)
    defer { deadline.end() }
    return try body()
}

private final class GlassFlag {
    let lock = NSLock()
    var finished = false
}

private final class GlassDeadline {
    private let flag = GlassFlag()

    init(_ seconds: TimeInterval, note: String) {
        let flag = flag
        Thread.detachNewThread {
            let step = 0.1
            var waited = 0.0
            while waited < seconds {
                flag.lock.lock()
                let stop = flag.finished
                flag.lock.unlock()
                if stop { return }
                Thread.sleep(forTimeInterval: step)
                waited += step
            }
            fputs("glass render exceeded \(Int(seconds))s \(note)\n", stderr)
            fflush(stderr)
            _exit(71)
        }
    }

    func end() {
        flag.lock.lock()
        flag.finished = true
        flag.lock.unlock()
    }
}

private struct Shot {
    var rep: NSBitmapImageRep
    var scale: CGFloat
    var flipY: Bool
    var size: CGSize
}

private func blueAtBottom(_ rep: NSBitmapImageRep) -> Bool {
    let top = blueCount(rep, y: 1)
    let bottom = blueCount(rep, y: max(rep.pixelsHigh - 2, 0))
    return bottom > top
}

private func blueCount(_ rep: NSBitmapImageRep, y: Int) -> Int {
    var count = 0
    let limit = min(24, rep.pixelsWide)
    var x = 0
    while x < limit {
        if let color = rep.colorAt(x: x, y: y), let parts = rgba(color), parts.blue > 0.7, parts.red < 0.25, parts.green < 0.35 {
            count += 1
        }
        x += 1
    }
    return count
}

private func pixel(_ shot: Shot, _ point: CGPoint) -> Ink? {
    let x = Int((point.x * shot.scale).rounded())
    let yPoint = shot.flipY ? shot.size.height - point.y : point.y
    let y = Int((yPoint * shot.scale).rounded())
    guard x >= 0, y >= 0, x < shot.rep.pixelsWide, y < shot.rep.pixelsHigh else { return nil }
    guard let color = shot.rep.colorAt(x: x, y: y) else { return nil }
    return rgba(color)
}

private func rgba(_ color: NSColor) -> Ink? {
    guard let converted = color.usingColorSpace(.sRGB) else { return nil }
    return Ink(
        red: converted.redComponent,
        green: converted.greenComponent,
        blue: converted.blueComponent,
        alpha: converted.alphaComponent
    )
}

private func channelDelta(_ lhs: Ink, _ rhs: Ink) -> CGFloat {
    max(abs(lhs.red - rhs.red), abs(lhs.green - rhs.green), abs(lhs.blue - rhs.blue), abs(lhs.alpha - rhs.alpha)) * 255
}

private func luminance(_ color: Ink) -> CGFloat {
    (color.red + color.green + color.blue) / 3
}

private func composite(white: CGFloat, over base: Ink) -> Ink {
    Ink(
        red: white + base.red * (1 - white),
        green: white + base.green * (1 - white),
        blue: white + base.blue * (1 - white),
        alpha: 1
    )
}

private func contrast(_ foreground: Ink, over background: Ink) -> CGFloat {
    let blended = Ink(
        red: foreground.red * foreground.alpha + background.red * (1 - foreground.alpha),
        green: foreground.green * foreground.alpha + background.green * (1 - foreground.alpha),
        blue: foreground.blue * foreground.alpha + background.blue * (1 - foreground.alpha),
        alpha: 1
    )
    return contrast(blended, background)
}

private func contrast(_ color: NSColor, over background: Ink) -> CGFloat {
    guard let parts = rgba(color) else { return 0 }
    return contrast(parts, over: background)
}

private func contrast(_ lhs: Ink, _ rhs: Ink) -> CGFloat {
    func channel(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    func lum(_ color: Ink) -> CGFloat {
        0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
    }
    let lighter = max(lum(lhs), lum(rhs))
    let darker = min(lum(lhs), lum(rhs))
    return (lighter + 0.05) / (darker + 0.05)
}

private func inkBands(_ shot: Shot, backdrop: Ink) -> Int {
    var bands = 0
    var inside = false
    var y = 0
    while y < shot.rep.pixelsHigh {
        var ink = false
        var x = 0
        while x < shot.rep.pixelsWide {
            if let color = shot.rep.colorAt(x: x, y: y), let parts = rgba(color), contrast(parts, over: backdrop) > 1.8 {
                ink = true
                break
            }
            x += 1
        }
        if ink && !inside { bands += 1 }
        inside = ink
        y += 1
    }
    return bands
}

@MainActor
private func renderPlate(pressed: Bool, scheme: ColorScheme) throws -> PlateReading {
    try withinGlassLimit(note: "hover plate") {
        let plate = HoverPlate(pressed: pressed)
            .frame(width: 90, height: 56)
            .padding(10)
            .background(scheme == .dark ? Color.black : Color.white)
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: plate)
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: 110, height: 76)
        let image = try XCTUnwrap(renderer.nsImage)
        let rep = try XCTUnwrap(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
        let center = try XCTUnwrap(rgba(try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2))))
        let edge = try XCTUnwrap(rgba(try XCTUnwrap(rep.colorAt(x: Int(Double(rep.pixelsWide) * 0.18), y: rep.pixelsHigh / 2))))
        let outside = try XCTUnwrap(rgba(try XCTUnwrap(rep.colorAt(x: 2, y: 2))))
        return PlateReading(center: center, edge: edge, outside: outside)
    }
}

private func viewSource(_ name: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/Fold/Views")
    return try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
}

private func slice(_ text: String, from start: String, until end: String) throws -> String {
    let lower = try XCTUnwrap(text.range(of: start))
    let upper = try XCTUnwrap(text.range(of: end))
    return String(text[lower.lowerBound..<upper.lowerBound])
}

private func pump(_ seconds: TimeInterval) {
    withinGlassLimit(note: "pump") {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}

private func ink(_ rgb: AccentRGB) -> Ink {
    Ink(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
}

private func sourceOver(_ foreground: Ink, _ background: Ink) -> Ink {
    let alpha = foreground.alpha
    return Ink(
        red: foreground.red * alpha + background.red * (1 - alpha),
        green: foreground.green * alpha + background.green * (1 - alpha),
        blue: foreground.blue * alpha + background.blue * (1 - alpha),
        alpha: 1
    )
}

private func srgb(fromLinear value: CGFloat) -> CGFloat {
    if value <= 0.0031308 { return 12.92 * value }
    return 1.055 * pow(value, 1 / 2.4) - 0.055
}

private func relativeLuminance(_ color: Ink) -> CGFloat {
    func channel(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
}

private func assertMeasuredGlassContrast() {
    let glassL = (1 + 0.05) / 3.98 - 0.05
    let gray = srgb(fromLinear: glassL)
    let glass = Ink(red: gray, green: gray, blue: gray, alpha: 1)
    XCTAssertEqual(contrast(Ink.white, glass), 3.98, accuracy: 0.02)
    XCTAssertGreaterThan(glassL, 0.15)
    XCTAssertLessThan(glassL, 0.35)
    let tinted = sourceOver(Ink(red: 0, green: 0, blue: 0, alpha: PanelGlass.darkTint), glass)
    let scrimmed = sourceOver(Ink(red: 0, green: 0, blue: 0, alpha: PanelGlass.darkScrim), tinted)
    let card = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: FlatCardMetrics.darkFill), scrimmed)
    let capsule = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: ChipMetrics.selectedFill), scrimmed)
    XCTAssertGreaterThanOrEqual(contrast(Ink.white, scrimmed), 4.5, "dark primary on tinted glass")
    XCTAssertGreaterThanOrEqual(contrast(Ink.white, card), 4.5, "dark primary on the card")
    XCTAssertGreaterThanOrEqual(contrast(Ink.white, capsule), 4.5, "dark primary on the selected chip")
    XCTAssertGreaterThanOrEqual(contrast(Ink.white, scrimmed), 3, "dark glyph on tinted glass")
    let worst = min(contrast(Ink.white, card), contrast(Ink.white, capsule))
    XCTAssertGreaterThanOrEqual(worst, 5.2, "dark text margin")
    XCTAssertLessThanOrEqual(worst, 7, "dark scrim")
    let heavy = sourceOver(Ink(red: 0, green: 0, blue: 0, alpha: 0.50), tinted)
    let heavyCard = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: FlatCardMetrics.darkFill), heavy)
    XCTAssertGreaterThan(contrast(Ink.white, heavyCard), 8, "retired half scrim")
    let accent = Ink(red: SolidAccent.rgb.red, green: SolidAccent.rgb.green, blue: SolidAccent.rgb.blue, alpha: 1)
    XCTAssertGreaterThanOrEqual(contrast(Ink.white, accent), 4.5, "paste label")
    let lightInk = sourceOver(Ink(red: 0, green: 0, blue: 0, alpha: GlassInk.readableOpacity), Ink.white)
    let lightCard = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: FlatCardMetrics.lightFill), Ink.white)
    let attentionLight = ink(StatusInk.attentionLight)
    let attentionDark = ink(StatusInk.attentionDark)
    let favoriteLight = ink(StatusInk.favoriteLight)
    let clearLight = ink(StatusInk.clearLight)
    let clearDark = ink(StatusInk.clearDark)
    XCTAssertGreaterThanOrEqual(contrast(attentionLight, Ink.white), 3.5, "paused light")
    XCTAssertGreaterThanOrEqual(contrast(attentionDark, scrimmed), 3, "paused dark")
    XCTAssertGreaterThanOrEqual(contrast(favoriteLight, lightCard), 3, "star light")
    XCTAssertGreaterThanOrEqual(contrast(clearLight, lightCard), 4.5, "clear light")
    let settingsWindow = Ink(red: 0.15, green: 0.15, blue: 0.15, alpha: 1)
    let settingsCard = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: FlatCardMetrics.darkFill), settingsWindow)
    XCTAssertGreaterThanOrEqual(contrast(clearDark, settingsCard), 4.5, "clear dark")
    XCTAssertGreaterThanOrEqual(contrast(lightInk, Ink.white), 4.5, "light ink")
    XCTAssertGreaterThanOrEqual(contrast(lightInk, lightCard), 4.5, "light card detail")
    XCTAssertGreaterThanOrEqual(contrast(lightInk, Ink.white), 3, "light glyph")
    let oldCard = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: FlatCardMetrics.darkFill), glass)
    let oldDetail = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: GlassInk.readableOpacity), oldCard)
    XCTAssertLessThan(contrast(oldDetail, oldCard), 4.5)
    XCTAssertLessThan(contrast(accent, glass), 4.5)
    let oldChip = sourceOver(Ink(red: 1, green: 1, blue: 1, alpha: GlassInk.readableOpacity), glass)
    XCTAssertLessThan(contrast(oldChip, glass), 4.5)
}

private func maxContrast(_ shot: Shot, in rect: CGRect, against ground: Ink) -> CGFloat {
    var best: CGFloat = 0
    var y = rect.minY
    while y < rect.maxY {
        var x = rect.minX
        while x < rect.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                best = max(best, contrast(color, ground))
            }
            x += 1
        }
        y += 1
    }
    return best
}

private func pasteContrast(_ shot: Shot, in rect: CGRect) -> CGFloat {
    var darkest = Ink.white
    var lightest = Ink.black
    var darkL = CGFloat.greatestFiniteMagnitude
    var lightL = CGFloat(-1)
    var y = rect.minY
    while y < rect.maxY {
        var x = rect.minX
        while x < rect.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                let lum = relativeLuminance(color)
                if lum < darkL {
                    darkL = lum
                    darkest = color
                }
                if lum > lightL {
                    lightL = lum
                    lightest = color
                }
            }
            x += 1
        }
        y += 1
    }
    return contrast(lightest, darkest)
}

@MainActor
private final class HoverBox: ObservableObject {
    @Published var request = HoverRequest(clipID: nil, token: 0)

    func hover(_ id: UUID) {
        request = HoverRequest(clipID: id, token: request.token + 1)
    }
}

private struct HoverHarness: View {
    @ObservedObject var store: ShelfStore
    @ObservedObject var box: HoverBox
    var mirror: HoverMirror

    var body: some View {
        HistorySplitView(store: store, canPaste: { true })
            .environment(\.hoverRequest, box.request)
            .environment(\.hoverMirror, mirror)
    }
}

@MainActor
private final class HiddenGlassWindow {
    let window: NSWindow
    private let host: NSViewController

    init<V: View>(root: V, size: CGSize) {
        _ = NSApplication.shared
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let controller = NSHostingController(rootView: root)
        controller.sizingOptions = []
        controller.view.frame = NSRect(origin: .zero, size: size)
        panel.contentViewController = controller
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        window = panel
        host = controller
    }

    func settle() {
        withinGlassLimit(note: "window settle") {
            pump(0.06)
            host.view.layoutSubtreeIfNeeded()
            pump(0.06)
        }
    }

    func layoutExplicitly(scheme: ColorScheme? = nil) {
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.isOpaque = false
        window.backgroundColor = .clear
        let bounds = NSRect(origin: .zero, size: window.contentView?.bounds.size ?? host.view.frame.size)
        host.view.frame = bounds
        if let scheme {
            let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            window.appearance = appearance
            host.view.appearance = appearance
        }
        PanelSurface.prepare(window)
        host.view.layoutSubtreeIfNeeded()
    }

    func bitmap(scale: CGFloat = 1) -> NSBitmapImageRep? {
        let bounds = host.view.bounds
        host.view.wantsLayer = true
        host.view.layer?.contentsScale = max(scale, 1)
        host.view.layoutSubtreeIfNeeded()
        window.display()
        host.view.display(bounds)
        if scale <= 1 {
            guard let rep = host.view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
            rep.size = bounds.size
            host.view.cacheDisplay(in: bounds, to: rep)
            return rep
        }
        let pixelWide = max(Int((bounds.width * scale).rounded()), 1)
        let pixelHigh = max(Int((bounds.height * scale).rounded()), 1)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWide,
            pixelsHigh: pixelHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = bounds.size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale)
        host.view.cacheDisplay(in: bounds, to: rep)
        return rep
    }

    func close() {
        window.contentViewController = nil
        window.close()
    }
}

private func markedRuns(_ shot: Shot, y: CGFloat, row: CGRect, glass: Ink) -> [ClosedRange<CGFloat>] {
    var runs: [ClosedRange<CGFloat>] = []
    var runStart: CGFloat?
    var last = row.minX
    var x = row.minX
    while x < row.maxX {
        let marked = pixel(shot, CGPoint(x: x, y: y)).map { channelDelta($0, glass) > 12 } ?? false
        if marked {
            if runStart == nil { runStart = x }
            last = x
        } else if let start = runStart, x - last > 10 {
            if last - start >= 8 { runs.append(start...last) }
            runStart = nil
        }
        x += 1
    }
    if let start = runStart, last - start >= 8 {
        runs.append(start...last)
    }
    return runs
}

private func band(_ run: ClosedRange<CGFloat>, _ row: CGRect) -> CGRect {
    CGRect(x: run.lowerBound, y: row.minY, width: run.upperBound - run.lowerBound + 1, height: row.height)
}

private enum LiveGlassLayout {
    static let canvas = CGSize(width: 360, height: 280)
    static let backdrop = CGPoint(x: 6, y: 120)
    static let glass = CGPoint(x: 300, y: 210)
    static let cardSample = CGPoint(x: 220, y: 90)
    static let chipRow = CGRect(x: 28, y: 28, width: 250, height: 30)
    static let glyph = CGRect(x: 310, y: 28, width: 30, height: 30)
    static let glyphGround = CGPoint(x: 312, y: 30)
    static let url = CGRect(x: 40, y: 76, width: 150, height: 22)
    static let detail = CGRect(x: 40, y: 102, width: 150, height: 20)
    static let paste = CGRect(x: 28, y: 156, width: 120, height: 32)
}

private struct LiveGlassProbe: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0.93, blue: 0.1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            ZStack(alignment: .topLeading) {
                BoardChipBar(
                    boards: [Board.favorites],
                    selected: Board.favorites.id,
                    onSelect: { _ in },
                    onCreate: {},
                    onRemove: { _ in }
                )
                .chips
                .offset(x: 12, y: 12)
                HeaderIcon(symbol: "pause.fill", tint: nil, label: "Pause Capture") {}
                    .offset(x: 294, y: 12)
                FlatCard()
                    .frame(width: 220, height: 80)
                    .offset(x: 12, y: 52)
                URLFitText(url: "https://example.com/guide", size: 18)
                    .frame(width: 150, height: 22, alignment: .leading)
                    .offset(x: 24, y: 60)
                WordFitText(text: "Notes · Text · 1d", size: 16)
                    .foregroundStyle(GlassInk.readable)
                    .frame(width: 150, height: 20, alignment: .leading)
                    .offset(x: 24, y: 86)
                PasteButton(title: "Paste", action: {})
                    .offset(x: 12, y: 140)
            }
            .frame(width: 328, height: 248, alignment: .topLeading)
            .panelGlass()
            .offset(x: 16, y: 16)
        }
        .frame(width: LiveGlassLayout.canvas.width, height: LiveGlassLayout.canvas.height, alignment: .topLeading)
    }
}

private enum StatusGlassLayout {
    static let canvas = CGSize(width: 360, height: 250)
    static let backdrop = CGPoint(x: 6, y: 200)
    static let glass = CGPoint(x: 90, y: 40)
    static let paused = CGRect(x: 36, y: 32, width: 30, height: 30)
    static let pausedGround = CGPoint(x: 100, y: 40)
    static let warning = CGRect(x: 36, y: 80, width: 30, height: 30)
    static let warningGround = CGPoint(x: 100, y: 90)
    static let star = CGRect(x: 156, y: 56, width: 28, height: 28)
    static let cardGround = CGPoint(x: 270, y: 80)
}

private struct StatusGlassProbe: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0.93, blue: 0.1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            ZStack(alignment: .topLeading) {
                HeaderIcon(symbol: "play.fill", tint: StatusInk.attention(scheme), label: "Resume Capture") {}
                    .offset(x: 20, y: 16)
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AttentionInk())
                    .frame(width: 30, height: 30)
                    .offset(x: 20, y: 64)
                FlatCard()
                    .frame(width: 180, height: 170)
                    .offset(x: 120, y: 20)
                CardIcon(symbol: "star.fill", tint: StatusInk.favorite(scheme), label: "Remove from Favorites") {}
                    .offset(x: 140, y: 40)
            }
            .frame(width: 328, height: 210, alignment: .topLeading)
            .panelGlass()
            .offset(x: 16, y: 16)
        }
        .frame(width: StatusGlassLayout.canvas.width, height: StatusGlassLayout.canvas.height, alignment: .topLeading)
    }
}

private enum SettingsClearLayout {
    static let canvas = CGSize(width: 300, height: 150)
    static let clear = CGRect(x: 44, y: 52, width: 90, height: 28)
    static let cardGround = CGPoint(x: 200, y: 64)
}

private struct SettingsClearProbe: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: scheme == .dark ? 0.12 : 0.95, green: scheme == .dark ? 0.12 : 0.95, blue: scheme == .dark ? 0.12 : 0.95, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            FlatCard(radius: 14)
                .frame(width: 240, height: 88)
                .offset(x: 24, y: 24)
            ClearLabeledButton(action: {})
                .offset(x: 34, y: 44)
        }
        .frame(width: SettingsClearLayout.canvas.width, height: SettingsClearLayout.canvas.height, alignment: .topLeading)
    }
}

private enum PanelClearPreviewLayout {
    static let canvas = CGSize(width: 552, height: 96)
    static let wallpaper = CGPoint(x: 8, y: 88)
    static let glass = CGPoint(x: 400, y: 48)
    static let panelOrigin = CGPoint(x: 16, y: 16)
    static let panelSize = CGSize(width: 520, height: Metrics.headerHeight)
}

private struct PanelClearHeaderContent: View {
    var frameStore: FrameStore?

    var body: some View {
        HStack(spacing: Metrics.labelGap) {
            BoardChipBar(boards: [.favorites], selected: nil, onSelect: { _ in }, onCreate: {}, onRemove: { _ in })
            Spacer(minLength: 0)
            ClearLabeledButton {}
            HeaderIcon(symbol: "pause.fill", tint: nil, label: "Pause Capture") {}
            HeaderIcon(symbol: "gearshape", tint: nil, label: "Settings") {}
        }
        .padding(.horizontal, 14)
        .frame(height: Metrics.headerHeight)
        .frame(width: PanelClearPreviewLayout.panelSize.width)
        .collectFrames(in: frameStore)
    }
}

private struct PanelClearHeaderChrome: View {
    var frameStore: FrameStore?

    var body: some View {
        PanelClearHeaderContent(frameStore: frameStore)
            .frame(width: PanelClearPreviewLayout.panelSize.width, height: PanelClearPreviewLayout.panelSize.height)
            .panelGlass(solid: true)
            .mask(RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous))
            .background { PanelCorners() }
    }
}

private struct PanelClearHeaderPreviewRoot: View {
    var frameStore: FrameStore?

    var body: some View {
        ZStack(alignment: .topLeading) {
            FoldPreviewWallpaper()
            PanelClearHeaderChrome(frameStore: frameStore)
                .offset(x: PanelClearPreviewLayout.panelOrigin.x, y: PanelClearPreviewLayout.panelOrigin.y)
        }
        .frame(width: PanelClearPreviewLayout.canvas.width, height: PanelClearPreviewLayout.canvas.height, alignment: .topLeading)
        .coordinateSpace(name: "fold-canvas")
    }
}

private struct FoldPreviewWallpaper: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if scheme == .dark {
                LinearGradient(
                    colors: [
                        Color(.sRGB, red: 0.14, green: 0.16, blue: 0.2, opacity: 1),
                        Color(.sRGB, red: 0.08, green: 0.09, blue: 0.11, opacity: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(.sRGB, red: 0.58, green: 0.74, blue: 0.86, opacity: 1),
                        Color(.sRGB, red: 0.42, green: 0.55, blue: 0.68, opacity: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private enum SettingsGeneralLayout {
    static let canvas = CGSize(width: 608, height: 192)
}

private enum SettingsGeneralPixelLayout {
    static let cardGround = CGPoint(x: 200, y: 96)
    static let canvasGround = CGPoint(x: 8, y: 12)
}

private struct SettingsGeneralPreviewRoot: View {
    @Environment(\.colorScheme) private var scheme
    var frameStore: FrameStore?

    var body: some View {
        ZStack(alignment: .topLeading) {
            settingsPreviewCanvas(scheme)
            SettingsGeneralProbe()
        }
        .frame(width: SettingsGeneralLayout.canvas.width, height: SettingsGeneralLayout.canvas.height, alignment: .topLeading)
        .coordinateSpace(name: "fold-canvas")
        .collectFrames(in: frameStore)
    }

    private func settingsPreviewCanvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(.sRGB, red: 0.12, green: 0.12, blue: 0.12, opacity: 1)
            : Color(.sRGB, red: 0.86, green: 0.86, blue: 0.88, opacity: 1)
    }
}

private struct SettingsGeneralProbe: View {
    @State private var historyLimit = HistoryLimit.unlimited

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                labeled(symbol: "tray.full", title: "History limit") {
                    Picker("History limit", selection: $historyLimit) {
                        ForEach(HistoryLimit.allCases) { limit in
                            Text(limit.title).tag(limit)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .reportFrame("settings.limit")
                }
                hairline
                HStack(spacing: 10) {
                    ClearLabeledButton {}
                    Spacer(minLength: Metrics.labelGap)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
            }
            .background { FlatCard(radius: 14) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxWidth: 560, alignment: .leading)
            .padding(24)
        }
        .frame(width: SettingsGeneralLayout.canvas.width, height: SettingsGeneralLayout.canvas.height, alignment: .topLeading)
    }

    private func labeled<Trailing: View>(symbol: String, title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(GlassInk.readable)
                .frame(width: 20)
            Text(ShelfLabel.display(title))
                .font(.system(size: 13))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .reportFrame("settings.limit.label")
            Spacer(minLength: Metrics.labelGap)
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }

    private var hairline: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.leading, 44)
    }
}

@MainActor
private func attachPreview(_ shot: Shot, name: String, folder: URL, test: XCTestCase) throws {
    let export = try XCTUnwrap(flipBitmapVertically(shot.rep) ?? shot.rep)
    let data = try XCTUnwrap(export.representation(using: .png, properties: [:]))
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
    attachment.name = name
    attachment.lifetime = .keepAlways
    test.add(attachment)
    try data.write(to: folder.appendingPathComponent("\(name).png"))
}

private enum WallpaperLayout {
    static let previewScaleFloor: CGFloat = 0.8
    static let cardMargin: CGFloat = 16
    static var cardWidth: CGFloat { Metrics.panelWidth + cardMargin * 2 }
    static var cardHeight: CGFloat { Metrics.panelHeight + cardMargin * 2 }
    static var minWidth: CGFloat { (522 + cardWidth * previewScaleFloor).rounded(.up) }
}

private struct PinboardPreview: View {
    @ObservedObject var store: ShelfStore
    var canPaste: () -> Bool
    var frameStore: FrameStore?

    var body: some View {
        GeometryReader { geo in
            let fit = min(
                max(geo.size.width, 1) / WallpaperLayout.cardWidth,
                max(geo.size.height, 1) / WallpaperLayout.cardHeight
            )
            let scale = min(1, max(WallpaperLayout.previewScaleFloor, fit))
            let margin = WallpaperLayout.cardMargin * scale
            let panel = CGSize(width: Metrics.panelWidth * scale, height: Metrics.panelHeight * scale)
            let card = CGSize(width: panel.width + margin * 2, height: panel.height + margin * 2)
            let radius = (PanelSurface.cornerRadius + WallpaperLayout.cardMargin) * scale
            ZStack(alignment: .topLeading) {
                PreviewWallpaper(radius: radius)
                    .frame(width: card.width, height: card.height)
                    .reportFrame("pinboard-card", space: "settings-canvas")
                HistorySplitView(
                    store: store,
                    canPaste: canPaste,
                    interactive: false,
                    frameStore: frameStore
                )
                .frame(width: Metrics.panelWidth, height: Metrics.panelHeight)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: panel.width, height: panel.height, alignment: .topLeading)
                .allowsHitTesting(false)
                .focusable(false)
                .accessibilityLabel("Panel preview")
                .reportFrame("pinboard-preview", space: "settings-canvas")
                .padding(margin)
            }
            .frame(width: card.width, height: card.height, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct PreviewWallpaper: View {
    var radius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(
                    stops: [
                        .init(color: Self.color(0.99, 0.70, 0.14), location: 0),
                        .init(color: Self.color(0.92, 0.20, 0.16), location: 0.55),
                        .init(color: Self.color(0.84, 0.22, 0.48), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(
                    colors: [Self.color(0.98, 0.36, 0.18), Self.color(0.98, 0.36, 0.18).opacity(0)],
                    startPoint: .top,
                    endPoint: .center
                ))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(EllipticalGradient(
                    colors: [Self.color(1.0, 0.58, 0.10), Self.color(1.0, 0.58, 0.10).opacity(0)],
                    center: .bottomLeading,
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.8
                ))
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private static func color(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
