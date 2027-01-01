import AppKit
import Carbon
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    let label: String
    let shortcut: GlobalShortcut?
    let conflicts: [GlobalShortcut]
    let apply: (GlobalShortcut) -> Void
    let changed: (Bool) -> Void
    let warn: (String?) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton(title: "", target: nil, action: nil)
        button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.focusRingType = .exterior
        button.target = button
        button.action = #selector(RecorderButton.begin)
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.recorder = self
        button.refresh()
    }

    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) { button.finish() }

    final class RecorderButton: NSButton {
        var recorder: ShortcutRecorder?
        private var recording = false
        private var hoverTrackingArea: NSTrackingArea?
        private var hovering = false

        override var acceptsFirstResponder: Bool { true }

        func refresh() {
            let shortcut = recorder?.shortcut?.label
            if recording {
                title = "Type shortcut…  Esc to cancel"
            } else {
                title = shortcut.map { "Change \($0)…" } ?? "Set Shortcut…"
            }
            if hovering && !recording {
                attributedTitle = NSAttributedString(string: title, attributes: [
                    .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                    .foregroundColor: NSColor.controlAccentColor,
                ])
            }
            if recording {
                toolTip = "Type a new shortcut. Press Escape to cancel."
            } else {
                toolTip = shortcut == nil ? "Click to set a shortcut." : "Click to change the shortcut."
            }
            setAccessibilityLabel(recorder?.label)
            setAccessibilityValue(recording ? "Recording" : (shortcut ?? "No shortcut set"))
            setAccessibilityHelp(recording ? toolTip : "Activate to set or change the shortcut.")
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard recording else { return }
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 2.75), xRadius: 6, yRadius: 6)
            outline.lineWidth = 1.5
            NSColor.controlAccentColor.setStroke()
            outline.stroke()
        }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .pointingHand)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard hoverTrackingArea == nil else { return }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            hoverTrackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            refresh()
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            refresh()
        }

        @objc func begin() {
            if recording { finish(); return }
            guard let window, window.makeFirstResponder(self) else { return }
            recording = true
            recorder?.warn(nil)
            recorder?.changed(true)
            NotificationCenter.default.addObserver(self, selector: #selector(finish), name: NSWindow.didResignKeyNotification, object: window)
            refresh()
        }

        @objc func finish() {
            guard recording else { return }
            recording = false
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            recorder?.changed(false)
            refresh()
        }

        override func resignFirstResponder() -> Bool {
            finish()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording else { return super.performKeyEquivalent(with: event) }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == kVK_Escape { finish(); return }
            guard let shortcut = GlobalShortcut(event: event) else {
                recorder?.warn("Use Control, Option or Shift-Command with a letter or number. Escape cancels.")
                return
            }
            guard !(recorder?.conflicts.contains(where: { shortcut.conflicts(with: $0) }) ?? false) else {
                recorder?.warn("Fold already uses this shortcut. Choose another combination.")
                return
            }
            recorder?.warn(nil)
            recorder?.apply(shortcut)
            finish()
        }
    }
}
