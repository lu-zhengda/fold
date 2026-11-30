import AppKit
import SwiftUI
import XCTest
@testable import Fold

final class PanelSurfaceTests: XCTestCase {
    override func setUp() {
        super.setUp()
        setvbuf(stdout, nil, _IONBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
    }

    @MainActor
    func testCornersApplyWhenAttachedToWindow() throws {
        _ = NSApplication.shared
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let view = PanelCorners.CornerView()
        panel.contentView?.addSubview(view)
        let layer = try XCTUnwrap(panel.contentView?.superview?.layer)
        XCTAssertEqual(layer.cornerRadius, PanelSurface.cornerRadius)
        XCTAssertEqual(layer.cornerCurve, .continuous)
        XCTAssertFalse(layer.masksToBounds)
        XCTAssertEqual(layer.shadowOpacity, 0)
        XCTAssertNil(layer.shadowPath)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertEqual(panel.backgroundColor, .clear)
        let contentLayer = try XCTUnwrap(panel.contentView?.layer)
        XCTAssertFalse(contentLayer.isOpaque)
        XCTAssertEqual(contentLayer.backgroundColor?.alpha ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(contentLayer.cornerRadius, PanelSurface.cornerRadius)
        XCTAssertTrue(contentLayer.masksToBounds)
        view.removeFromSuperview()
    }

    @MainActor
    func testFullSizeBackingsAreClippedToTheGlass() throws {
        _ = NSApplication.shared
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let bounds = try XCTUnwrap(panel.contentView?.bounds)
        let effect = NSVisualEffectView(frame: bounds)
        let host = NSHostingView(rootView: Color.clear)
        panel.contentView?.addSubview(effect)
        panel.contentView?.addSubview(host)
        effect.frame = bounds
        host.frame = bounds
        let view = PanelCorners.CornerView()
        panel.contentView?.addSubview(view)
        effect.frame = bounds
        host.frame = bounds
        PanelSurface.prepare(panel)
        for backing in [effect as NSView, host as NSView] {
            let layer = try XCTUnwrap(backing.layer)
            XCTAssertEqual(layer.cornerRadius, PanelSurface.cornerRadius)
            XCTAssertTrue(layer.masksToBounds)
            XCTAssertFalse(layer.isOpaque)
            XCTAssertEqual(layer.backgroundColor?.alpha ?? 1, 0, accuracy: 0.001)
        }
        XCTAssertFalse(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
        view.removeFromSuperview()
    }

    @MainActor
    func testPrepareKeepsPartialContentFills() throws {
        _ = NSApplication.shared
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let content = try XCTUnwrap(panel.contentView)
        let plate = NSView(frame: NSRect(x: 48, y: 64, width: 38, height: 38))
        let segment = NSView(frame: NSRect(x: 120, y: 64, width: 28, height: 28))
        let chip = NSVisualEffectView(frame: NSRect(x: 180, y: 60, width: 64, height: 32))
        content.addSubview(plate)
        content.addSubview(segment)
        content.addSubview(chip)
        paint(plate, alpha: 0.09, radius: 19)
        paint(segment, alpha: 0.22, radius: 14)
        chip.wantsLayer = true
        chip.layer?.cornerRadius = 16
        chip.layer?.backgroundColor = CGColor(srgbRed: 0.1, green: 0.45, blue: 1, alpha: 0.22)
        PanelSurface.prepare(panel)
        XCTAssertEqual(plate.layer?.cornerRadius ?? 0, 19, accuracy: 0.01)
        XCTAssertEqual(segment.layer?.cornerRadius ?? 0, 14, accuracy: 0.01)
        XCTAssertEqual(chip.layer?.cornerRadius ?? 0, 16, accuracy: 0.01)
        XCTAssertEqual(plate.layer?.backgroundColor?.alpha ?? 0, 0.09, accuracy: 0.01)
        XCTAssertEqual(segment.layer?.backgroundColor?.alpha ?? 0, 0.22, accuracy: 0.01)
        let full = try XCTUnwrap(content.layer)
        XCTAssertEqual(full.cornerRadius, PanelSurface.cornerRadius)
        XCTAssertEqual(full.backgroundColor?.alpha ?? 1, 0, accuracy: 0.001)
        XCTAssertTrue(full.masksToBounds)
    }

    @MainActor
    func testPreparedSurfaceLeavesNoLayerShadow() throws {
        _ = NSApplication.shared
        let windows: [NSWindow] = [
            NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            ),
            NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            ),
        ]
        for window in windows {
            let content = try XCTUnwrap(window.contentView)
            let frame = try XCTUnwrap(content.superview)
            content.wantsLayer = true
            frame.wantsLayer = true
            seedShadow(content.layer)
            seedShadow(frame.layer)
            seedShadow(frame.layer?.superlayer)
            PanelSurface.prepare(window)
            XCTAssertFalse(window.isOpaque)
            XCTAssertEqual(window.backgroundColor, .clear)
            XCTAssertFalse(window.hasShadow)
            assertNoShadow(from: content)
        }
    }

    @MainActor
    func testRelayoutKeepsPartialFillsAndReclipsCoveringBackings() throws {
        _ = NSApplication.shared
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 475),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let content = try XCTUnwrap(panel.contentView)
        let plate = NSView(frame: NSRect(x: 40, y: 40, width: 36, height: 36))
        let effect = NSVisualEffectView(frame: content.bounds)
        content.addSubview(plate)
        content.addSubview(effect)
        paint(plate, alpha: 0.08, radius: 10)
        PanelSurface.prepare(panel)
        XCTAssertEqual(plate.layer?.cornerRadius ?? 0, 10, accuracy: 0.01)
        XCTAssertEqual(effect.layer?.cornerRadius ?? 0, PanelSurface.cornerRadius)
        panel.setContentSize(NSSize(width: 860, height: 320))
        effect.frame = content.bounds
        plate.frame = NSRect(x: 40, y: 40, width: 36, height: 36)
        PanelSurface.prepare(panel)
        XCTAssertEqual(plate.layer?.cornerRadius ?? 0, 10, accuracy: 0.01)
        XCTAssertEqual(plate.layer?.backgroundColor?.alpha ?? 0, 0.08, accuracy: 0.01)
        XCTAssertEqual(effect.layer?.cornerRadius ?? 0, PanelSurface.cornerRadius)
        XCTAssertEqual(effect.layer?.masksToBounds, true)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertEqual(panel.contentView?.layer?.shadowOpacity ?? 1, 0)
    }

    @MainActor
    private func paint(_ view: NSView, alpha: CGFloat, radius: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.backgroundColor = CGColor(srgbRed: 0.1, green: 0.45, blue: 1, alpha: alpha)
    }

    private func seedShadow(_ layer: CALayer?) {
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 16
        layer?.shadowOffset = .zero
        layer?.shadowColor = NSColor.black.cgColor
        guard let layer else { return }
        layer.shadowPath = CGPath(rect: layer.bounds, transform: nil)
    }

    private func assertNoShadow(from content: NSView, file: StaticString = #filePath, line: UInt = #line) {
        var seenViews = Set<ObjectIdentifier>()
        var current: NSView? = content
        var sawLayer = false
        while let next = current, seenViews.insert(ObjectIdentifier(next)).inserted {
            if let layer = next.layer {
                sawLayer = true
                var seenLayers = Set<ObjectIdentifier>()
                var ancestor: CALayer? = layer
                while let parent = ancestor, seenLayers.insert(ObjectIdentifier(parent)).inserted {
                    XCTAssertEqual(parent.shadowOpacity, 0, file: file, line: line)
                    XCTAssertNil(parent.shadowPath, file: file, line: line)
                    ancestor = parent.superlayer
                }
            }
            current = next.superview
        }
        XCTAssertTrue(sawLayer, file: file, line: line)
    }
}
