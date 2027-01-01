import AppKit
import Carbon
import XCTest
@testable import Fold

final class ShortcutRecorderTests: XCTestCase {
    @MainActor
    func testRecordingInstructionsAndEscapeRestoreIdlePresentation() throws {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let button = ShortcutRecorder.RecorderButton(title: "", target: nil, action: nil)
        let content = try XCTUnwrap(window.contentView)
        content.addSubview(button)
        var changes: [Bool] = []
        var applied: [GlobalShortcut] = []
        button.recorder = ShortcutRecorder(
            label: "Open Fold shortcut",
            shortcut: .shelf,
            conflicts: [],
            apply: { applied.append($0) },
            changed: { changes.append($0) },
            warn: { _ in }
        )
        button.refresh()

        XCTAssertEqual(button.title, "Change ⌃⌥V…")
        XCTAssertEqual(button.toolTip, "Click to change the shortcut.")
        XCTAssertEqual(button.accessibilityLabel(), "Open Fold shortcut")
        XCTAssertEqual(button.accessibilityValue() as? String, "⌃⌥V")
        XCTAssertEqual(button.accessibilityHelp(), "Activate to set or change the shortcut.")

        button.begin()

        XCTAssertEqual(button.title, "Type shortcut…  Esc to cancel")
        XCTAssertEqual(button.accessibilityLabel(), "Open Fold shortcut")
        XCTAssertEqual(button.accessibilityValue() as? String, "Recording")
        XCTAssertEqual(button.accessibilityHelp(), "Type a new shortcut. Press Escape to cancel.")
        XCTAssertEqual(changes, [true])

        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: UInt16(kVK_Escape)
        ))
        button.keyDown(with: escape)

        XCTAssertEqual(button.title, "Change ⌃⌥V…")
        XCTAssertEqual(button.toolTip, "Click to change the shortcut.")
        XCTAssertEqual(button.accessibilityValue() as? String, "⌃⌥V")
        XCTAssertEqual(changes, [true, false])
        XCTAssertTrue(applied.isEmpty)
    }

    @MainActor
    func testUnsetShortcutOffersToSetIt() {
        _ = NSApplication.shared
        let button = ShortcutRecorder.RecorderButton(title: "", target: nil, action: nil)
        button.recorder = ShortcutRecorder(
            label: "Paste Stack shortcut", shortcut: nil, conflicts: [],
            apply: { _ in }, changed: { _ in }, warn: { _ in }
        )
        button.refresh()

        XCTAssertEqual(button.title, "Set Shortcut…")
        XCTAssertEqual(button.toolTip, "Click to set a shortcut.")
        XCTAssertEqual(button.accessibilityLabel(), "Paste Stack shortcut")
        XCTAssertEqual(button.accessibilityValue() as? String, "No shortcut set")
    }
}
