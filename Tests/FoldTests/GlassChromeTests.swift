import AppKit
import SwiftUI
import XCTest
@testable import Fold

final class GlassChromeTests: XCTestCase {
    @MainActor
    func testPanelCornersLeaveNoShadowInLightAndDark() throws {
        let clip = sampleClip(preview: "Shelf note")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let store = try makeStore(clips: [clip])
            defer { cleanup(store.folder) }
            let view = ShadowProbe(store: store.store)
            let shot = try capture(view, size: CGSize(width: 940, height: 555), scheme: scheme)
            let far = try XCTUnwrap(pixel(shot, CGPoint(x: 20, y: 540)))
            let beside = try XCTUnwrap(pixel(shot, CGPoint(x: 34, y: 240)))
            let corner = try XCTUnwrap(pixel(shot, CGPoint(x: 42, y: 42)))
            XCTAssertLessThanOrEqual(channelDelta(far, beside), 3, "\(scheme)")
            if corner.alpha > 0.2 {
                XCTAssertLessThanOrEqual(channelDelta(far, corner), 3, "\(scheme)")
            }
            XCTAssertGreaterThan(far.red, 0.85, "\(scheme)")
            XCTAssertGreaterThan(far.blue, 0.85, "\(scheme)")
            XCTAssertLessThan(far.green, 0.25, "\(scheme)")
            let accent = try XCTUnwrap(nearestAccent(shot, region: CGRect(x: 70, y: 90, width: 220, height: 36)))
            XCTAssertLessThanOrEqual(channelDelta(accent.color, accentRGB()), 20, "\(scheme)")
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
            let expected = composite(white: scheme == .dark ? 0.07 : 0.55, over: outside)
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
        try withWindow(HoverPlate(pressed: false).frame(width: 90, height: 56), size: CGSize(width: 90, height: 56), scheme: .dark) { _, host in
            host.layoutSubtreeIfNeeded()
            XCTAssertFalse(contains(NSVisualEffectView.self, in: host))
        }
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
            let frame = try XCTUnwrap(titleFrame(TitleProbe(), scheme: scheme))
            var clear = 0
            var seen = 0
            var y = frame.minY
            while y < frame.maxY {
                var x = frame.minX
                while x < frame.maxX {
                    if let color = pixel(shot, CGPoint(x: x, y: y)), color.red > 0.85, color.blue > 0.85, color.green < 0.25 {
                        clear += 1
                    }
                    seen += 1
                    x += 2
                }
                y += 2
            }
            XCTAssertGreaterThan(seen, 8, "\(scheme)")
            XCTAssertGreaterThan(Double(clear) / Double(seen), 0.2, "\(scheme)")
            let above = try XCTUnwrap(pixel(shot, CGPoint(x: frame.midX, y: max(frame.minY - 4, 2))))
            XCTAssertGreaterThan(above.red, 0.85, "\(scheme)")
            XCTAssertGreaterThan(above.blue, 0.85, "\(scheme)")
        }
    }

    @MainActor
    func testChromeMatchesAfterCollapseAndHeightRelayout() throws {
        let clip = sampleClip(preview: "Pinned layout")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let made = try makeStore(clips: [clip])
            defer { cleanup(made.folder) }
            let frames = FrameStore()
            let height = HeightBox(Metrics.panelHeight)
            let size = CGSize(width: 940, height: 555)
            try withWindow(ShelfProbe(store: made.store, height: height, frames: frames), size: size, scheme: scheme) { window, host in
                settle()
                let firstShot = try XCTUnwrap(rasterize(host))
                let region = CGRect(x: 70, y: 90, width: 220, height: 40)
                let first = try XCTUnwrap(nearestAccent(firstShot, region: region))
                PanelSurface.prepare(window)
                host.layoutSubtreeIfNeeded()
                settle()
                let prepared = try XCTUnwrap(rasterize(host))
                let preparedColor = try XCTUnwrap(pixel(prepared, first.point))
                XCTAssertLessThanOrEqual(channelDelta(preparedColor, first.color), 2, "\(scheme)")
                height.value = 320
                settle()
                host.layoutSubtreeIfNeeded()
                PanelSurface.prepare(window)
                settle()
                let shorter = try XCTUnwrap(rasterize(host))
                let shorterColor = try XCTUnwrap(pixel(shorter, first.point))
                XCTAssertLessThanOrEqual(channelDelta(shorterColor, first.color), 2, "\(scheme)")
                height.value = Metrics.panelHeight
                made.store.change { $0.clips = [] }
                settle()
                host.layoutSubtreeIfNeeded()
                made.store.change { $0.clips = [clip] }
                settle()
                host.layoutSubtreeIfNeeded()
                PanelSurface.prepare(window)
                settle()
                let restoredShot = try XCTUnwrap(rasterize(host))
                let restored = try XCTUnwrap(nearestAccent(restoredShot, region: region))
                XCTAssertLessThanOrEqual(channelDelta(restored.color, first.color), 2, "\(scheme)")
            }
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
            let frames = FrameStore()
            try withWindow(ChipProbe(boards: boards, frames: frames), size: CGSize(width: 280, height: 48), scheme: scheme) { _, host in
                settle()
                host.layoutSubtreeIfNeeded()
                let scrolls = collect(NSScrollView.self, in: host)
                XCTAssertFalse(scrolls.isEmpty, "\(scheme)")
                let width = scrolls.compactMap(\.documentView).map(\.frame.width).max() ?? 0
                XCTAssertGreaterThan(width, 260, "\(scheme)")
                let height = scrolls.compactMap(\.documentView).map(\.frame.height).max() ?? 0
                XCTAssertLessThan(height, 50, "\(scheme)")
            }
            let chips = frames.frames.filter { key, _ in
                key.hasPrefix("chip.") && !key.contains(".icon") && !key.contains(".label")
            }
            XCTAssertGreaterThanOrEqual(chips.count, names.count, "\(scheme)")
            let anchor = try XCTUnwrap(chips.values.first?.midY)
            for rect in chips.values {
                XCTAssertEqual(rect.midY, anchor, accuracy: 1.5, "\(scheme)")
            }
            let history = try XCTUnwrap(frames.frames["chip.history"])
            XCTAssertGreaterThan(history.maxX, 0)
            for board in boards {
                let chip = try XCTUnwrap(frames.frames["chip.\(board.id.uuidString)"], "\(scheme)")
                let label = try XCTUnwrap(frames.frames["chip.\(board.id.uuidString).label"], "\(scheme)")
                let icon = try XCTUnwrap(frames.frames["chip.\(board.id.uuidString).icon"], "\(scheme)")
                let measured = ShelfLabel.measure(ShelfLabel.display(board.name), font: ShelfLabel.uiFont(size: 13, emphasized: false))
                XCTAssertGreaterThanOrEqual(label.width + 1.5, measured, "\(scheme) \(board.name)")
                XCTAssertGreaterThanOrEqual(chip.width, label.width, "\(scheme)")
                XCTAssertGreaterThan(label.minX - icon.maxX, 5.5, "\(scheme) \(board.name)")
            }
            let union = chips.values.reduce(CGRect.null) { $0.union($1) }
            XCTAssertGreaterThan(union.width, 260, "\(scheme)")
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
            var formula: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                formula = contrast(GlassInk.nsColor, over: scheme == .dark ? Ink.black : Ink.white)
            }
            XCTAssertGreaterThanOrEqual(formula, 4.5, "\(scheme)")
            let plain = try capture(InkProbe(onCard: false), size: CGSize(width: 80, height: 40), scheme: scheme)
            let background = try XCTUnwrap(pixel(plain, CGPoint(x: 10, y: 20)))
            let ink = try XCTUnwrap(pixel(plain, CGPoint(x: 52, y: 20)))
            XCTAssertGreaterThanOrEqual(contrast(ink, over: background), 4.5, "\(scheme)")
            let card = try capture(InkProbe(onCard: true), size: CGSize(width: 80, height: 80), scheme: scheme)
            let cardFill = try XCTUnwrap(pixel(card, CGPoint(x: 40, y: 12)))
            let cardInk = try XCTUnwrap(pixel(card, CGPoint(x: 40, y: 40)))
            XCTAssertGreaterThanOrEqual(contrast(cardInk, over: cardFill), 4.5, "\(scheme)")
            let glass = try capture(GlassInkProbe(), size: CGSize(width: 140, height: 90), scheme: scheme)
            let glassFill = try XCTUnwrap(pixel(glass, CGPoint(x: 28, y: 45)))
            let glassInk = try XCTUnwrap(pixel(glass, CGPoint(x: 96, y: 45)))
            XCTAssertGreaterThanOrEqual(contrast(glassInk, over: glassFill), 4.5, "\(scheme)")
        }
    }

    @MainActor
    func testSolidAccentIsUnchangedOnGlass() throws {
        let expected = accentRGB()
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let shot = try capture(AccentProbe(), size: CGSize(width: 160, height: 100), scheme: scheme)
            let plain = try XCTUnwrap(pixel(shot, CGPoint(x: 30, y: 50)))
            let onGlass = try XCTUnwrap(pixel(shot, CGPoint(x: 98, y: 50)))
            XCTAssertLessThanOrEqual(channelDelta(plain, expected), 8, "\(scheme)")
            XCTAssertLessThanOrEqual(channelDelta(onGlass, plain), 8, "\(scheme)")
            XCTAssertGreaterThan(plain.alpha, 0.95, "\(scheme)")
        }
    }

    @MainActor
    func testHeaderPauseGlyphContrastsInLightAndDark() throws {
        let clip = sampleClip(preview: "Pause row")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let made = try makeStore(clips: [clip])
            defer { cleanup(made.folder) }
            let frames = FrameStore()
            let height = HeightBox(Metrics.panelHeight)
            try withWindow(
                ShelfProbe(store: made.store, height: height, frames: frames),
                size: CGSize(width: 940, height: 555),
                scheme: scheme
            ) { _, host in
                settle()
                host.layoutSubtreeIfNeeded()
                settle()
                let pause = try XCTUnwrap(frames.frames["pause"], "\(scheme)")
                let shot = try XCTUnwrap(rasterize(host))
                let ground = try XCTUnwrap(pixel(shot, CGPoint(x: pause.minX + 32, y: pause.midY + 40)), "\(scheme)")
                var best: CGFloat = 0
                var y = pause.minY + 40
                while y < pause.maxY + 40 {
                    var x = pause.minX + 40
                    while x < pause.maxX + 40 {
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
    }

    @MainActor
    func testSettingsPreviewHostsTheRealPanel() throws {
        let pinned = sampleClip(preview: "Pinned note", boards: [Board.favorites.id])
        let loose = sampleClip(preview: "Loose note")
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let made = try makeStore(clips: [loose, pinned])
            defer { cleanup(made.folder) }
            let frames = FrameStore()
            let settings = FoldSettings()
            let view = FoldSettingsView(
                settings: settings,
                store: made.store,
                frameStore: frames,
                initialPage: .pinboards
            )
            .frame(width: 1100, height: 720)
            try withWindow(view, size: CGSize(width: 1100, height: 720), scheme: scheme) { window, host in
                settle()
                host.layoutSubtreeIfNeeded()
                settle()
                XCTAssertTrue(window.isOpaque, "\(scheme)")
                XCTAssertTrue(window.hasShadow, "\(scheme)")
                XCTAssertTrue(containsIdentifier(PanelChrome.identifier, in: host), "\(scheme)")
                let panel = try XCTUnwrap(frames.frames["panel"], "\(scheme)")
                XCTAssertEqual(panel.width, Metrics.panelWidth, accuracy: 2, "\(scheme)")
                XCTAssertEqual(panel.height, Metrics.panelHeight, accuracy: 2, "\(scheme)")
                XCTAssertNotNil(frames.frames["row.\(pinned.id.uuidString)"], "\(scheme)")
                XCTAssertNil(frames.frames["row.\(loose.id.uuidString)"], "\(scheme)")
            }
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
        XCTAssertEqual(window.contentMinSize, NSSize(width: 960, height: 640))
        XCTAssertEqual(NSApp.activationPolicy(), .regular)
        XCTAssertFalse(window.isReleasedWhenClosed)
        presenter.show(settings: settings, store: made.store, enablePaste: {})
        XCTAssertTrue(presenter.window === window)
        window.close()
        settle()
        XCTAssertEqual(NSApp.activationPolicy(), .accessory)
    }
}

private struct ShadowProbe: View {
    @ObservedObject var store: ShelfStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            HistorySplitView(store: store, canPaste: { false }, interactive: false)
                .frame(width: Metrics.panelWidth, height: Metrics.panelHeight)
                .padding(40)
        }
    }
}

@MainActor
private final class HeightBox: ObservableObject {
    @Published var value: CGFloat
    init(_ value: CGFloat) { self.value = value }
}

private struct ShelfProbe: View {
    @ObservedObject var store: ShelfStore
    @ObservedObject var height: HeightBox
    var frames: FrameStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1)
            Color.blue.frame(width: 8, height: 8)
            HistorySplitView(store: store, canPaste: { false }, frameStore: frames)
                .frame(width: Metrics.panelWidth, height: height.value)
                .padding(40)
        }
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
                    .reportFrame("section-title")
                FlatCard().frame(width: 180, height: 36)
            }
            .padding(.top, 28)
            .padding(.leading, 16)
        }
        .coordinateSpace(name: "fold-canvas")
    }
}

private struct ChipProbe: View {
    var boards: [Board]
    var frames: FrameStore

    var body: some View {
        BoardChipBar(boards: boards, selected: nil, onSelect: { _ in }, onCreate: {}, onRemove: { _ in })
            .frame(width: 260, height: 36)
            .coordinateSpace(name: "fold-canvas")
            .onPreferenceChange(FramePreference.self) { frames.merge($0) }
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

    var body: some View {
        Group {
            if onCard {
                ZStack {
                    FlatCard()
                    Rectangle().fill(GlassInk.readable).frame(width: 28, height: 28)
                }
                .frame(width: 72, height: 72)
            } else {
                HStack(spacing: 0) {
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor)).frame(width: 36, height: 36)
                    Rectangle().fill(GlassInk.readable).frame(width: 36, height: 36)
                }
            }
        }
        .overlay(alignment: .topLeading) { Color.blue.frame(width: 6, height: 6).allowsHitTesting(false) }
    }
}

private struct GlassInkProbe: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            HStack(spacing: 12) {
                Color.clear.frame(width: 28, height: 28)
                Rectangle().fill(GlassInk.readable).frame(width: 28, height: 28)
            }
            .padding(18)
            .panelGlass()
        }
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
                .panelGlass()
        }
        .padding(10)
        .frame(width: 160, height: 100, alignment: .leading)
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
private func withWindow<V: View>(_ view: V, size: CGSize, scheme: ColorScheme, _ body: (NSWindow, NSView) throws -> Void) throws {
    let app = NSApplication.shared
    if app.activationPolicy() != .accessory {
        app.setActivationPolicy(.accessory)
    }
    let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    host.appearance = window.appearance
    window.contentView = host
    defer {
        window.orderOut(nil)
        window.contentView = nil
    }
    host.layoutSubtreeIfNeeded()
    window.layoutIfNeeded()
    try body(window, host)
}

@MainActor
private func capture<V: View>(_ view: V, size: CGSize, scheme: ColorScheme) throws -> Shot {
    var shot: Shot?
    try withWindow(view, size: size, scheme: scheme) { _, host in
        settle()
        host.layoutSubtreeIfNeeded()
        shot = try rasterize(host)
    }
    return try XCTUnwrap(shot)
}

private struct Shot {
    var rep: NSBitmapImageRep
    var scale: CGFloat
    var flipY: Bool
    var size: CGSize
}

@MainActor
private func rasterize(_ host: NSView) throws -> Shot {
    let bounds = host.bounds
    let scale = max(host.window?.backingScaleFactor ?? 1, 1)
    let pixelsWide = max(Int((bounds.width * scale).rounded()), 1)
    let pixelsHigh = max(Int((bounds.height * scale).rounded()), 1)
    let rep = try XCTUnwrap(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelsWide,
        pixelsHigh: pixelsHigh,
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
    NSGraphicsContext.current = context
    host.displayIgnoringOpacity(bounds, in: context)
    NSGraphicsContext.restoreGraphicsState()
    let flip = blueAtBottom(rep)
    return Shot(rep: rep, scale: CGFloat(rep.pixelsWide) / bounds.width, flipY: flip, size: bounds.size)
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

@MainActor
private func nearestAccent(_ shot: Shot, region: CGRect) -> (point: CGPoint, color: Ink)? {
    let target = accentRGB()
    var bestPoint = CGPoint.zero
    var bestColor: Ink?
    var best = CGFloat.greatestFiniteMagnitude
    var y = region.minY
    while y < region.maxY {
        var x = region.minX
        while x < region.maxX {
            if let color = pixel(shot, CGPoint(x: x, y: y)) {
                let delta = channelDelta(color, target)
                if delta < best {
                    best = delta
                    bestPoint = CGPoint(x: x, y: y)
                    bestColor = color
                }
            }
            x += 3
        }
        y += 3
    }
    guard let bestColor, best <= 24 else { return nil }
    return (bestPoint, bestColor)
}

@MainActor
private func accentRGB() -> Ink {
    let parts = SolidAccent.rgb
    return Ink(red: parts.red, green: parts.green, blue: parts.blue, alpha: 1)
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

@MainActor
private func titleFrame(_ view: TitleProbe, scheme: ColorScheme) throws -> CGRect? {
    let frames = FrameStore()
    let host = TitleFrameHost(frames: frames).environment(\.colorScheme, scheme)
    var found: CGRect?
    try withWindow(host, size: CGSize(width: 240, height: 140), scheme: scheme) { _, _ in
        settle()
        found = frames.frames["section-title"]
    }
    return found
}

private struct TitleFrameHost: View {
    var frames: FrameStore

    var body: some View {
        TitleProbe()
            .onPreferenceChange(FramePreference.self) { frames.merge($0) }
    }
}

private func settle() {
    for _ in 0..<6 {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.03))
    }
}

private func containsIdentifier(_ identifier: String, in view: NSView) -> Bool {
    if view.identifier?.rawValue == identifier { return true }
    return view.subviews.contains { containsIdentifier(identifier, in: $0) }
}

private func contains<T: NSView>(_ type: T.Type, in view: NSView) -> Bool {
    if view is T { return true }
    return view.subviews.contains { contains(type, in: $0) }
}

private func collect<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    var found: [T] = []
    if let match = view as? T { found.append(match) }
    for subview in view.subviews {
        found.append(contentsOf: collect(type, in: subview))
    }
    return found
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
