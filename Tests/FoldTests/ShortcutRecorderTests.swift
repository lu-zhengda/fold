import AppKit
import Carbon
import XCTest
@testable import Fold

final class ShortcutRecorderTests: XCTestCase {
    @MainActor
    func testRecordingInstructionsAndEscapeRestoreIdlePresentation() throws {
        _ = NSApplication.shared
        let button = ShortcutRecorder.RecorderButton(title: "", target: nil, action: nil)
        let window = try makeWindow(containing: button)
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

        button.keyDown(with: try keyEvent(code: kVK_Escape, character: "\u{1b}", in: window))

        XCTAssertEqual(button.title, "Change ⌃⌥V…")
        XCTAssertEqual(button.toolTip, "Click to change the shortcut.")
        XCTAssertEqual(button.accessibilityValue() as? String, "⌃⌥V")
        XCTAssertEqual(changes, [true, false])
        XCTAssertTrue(applied.isEmpty)

        button.begin()
        XCTAssertTrue(window.makeFirstResponder(nil))
        XCTAssertEqual(button.title, "Change ⌃⌥V…")
        XCTAssertEqual(changes, [true, false, true, false])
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

    @MainActor
    func testValidationAndConflictsKeepRecordingUntilShortcutIsSaved() throws {
        _ = NSApplication.shared
        let button = ShortcutRecorder.RecorderButton(title: "", target: nil, action: nil)
        let window = try makeWindow(containing: button)
        var warnings: [String?] = []
        var changes: [Bool] = []
        var applied: [GlobalShortcut] = []
        var availabilityChecks: [[Bool]] = []
        button.recorder = ShortcutRecorder(
            label: "Paste Previous shortcut", shortcut: nil, conflicts: [.shelf],
            apply: { applied.append($0) }, changed: { changes.append($0) }, warn: { warnings.append($0) },
            isAvailable: {
                availabilityChecks.append(changes)
                return false
            }
        )

        button.begin()
        button.keyDown(with: try keyEvent(code: kVK_ANSI_V, character: "v", in: window))
        button.keyDown(with: try keyEvent(code: kVK_ANSI_V, character: "v", modifiers: [.control, .option], in: window))

        XCTAssertEqual(warnings.compactMap { $0 }, [
            "Use Control, Option or Shift-Command with a letter or number. Escape cancels.",
            "Fold already uses this shortcut. Choose another combination.",
        ])
        XCTAssertEqual(changes, [true])
        XCTAssertTrue(applied.isEmpty)
        XCTAssertEqual(button.accessibilityValue() as? String, "Recording")

        button.keyDown(with: try keyEvent(code: kVK_ANSI_B, character: "b", modifiers: [.control], in: window))

        XCTAssertEqual(applied, [GlobalShortcut(code: UInt16(kVK_ANSI_B), modifiers: UInt32(controlKey), key: "B")])
        XCTAssertEqual(changes, [true, false])
        XCTAssertEqual(availabilityChecks, [[true, false]])
        XCTAssertEqual(warnings.count, 4)
        XCTAssertNil(try XCTUnwrap(warnings.last))
    }

    @MainActor
    private func makeWindow(containing button: NSButton) throws -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        try XCTUnwrap(window.contentView).addSubview(button)
        return window
    }

    private func keyEvent(
        code: Int, character: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: character, charactersIgnoringModifiers: character,
            isARepeat: false, keyCode: UInt16(code)
        ))
    }
}
