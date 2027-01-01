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
    var isAvailable: () -> Bool = { true }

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
            guard recording || hovering else { return }
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 2.75), xRadius: 6, yRadius: 6)
            outline.lineWidth = 1.5
            let color: NSColor = recording ? .controlAccentColor : .labelColor.withAlphaComponent(0.45)
            color.setStroke()
            outline.stroke()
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
            needsDisplay = true
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            needsDisplay = true
        }

        @objc func begin() {
            if recording { cancel(); return }
            guard let window, window.makeFirstResponder(self) else { return }
            recording = true
            recorder?.warn(nil)
            recorder?.changed(true)
            NotificationCenter.default.addObserver(self, selector: #selector(cancel), name: NSWindow.didResignKeyNotification, object: window)
            refresh()
            if let toolTip { announce(toolTip) }
        }

        func finish() {
            guard recording else { return }
            recording = false
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            recorder?.changed(false)
            refresh()
        }

        @objc private func cancel() {
            guard recording else { return }
            finish()
            announce("Shortcut recording canceled.")
        }

        private func warn(_ message: String) {
            recorder?.warn(message)
            announce(message)
        }

        private func announce(_ message: String) {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
                .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        }

        override func resignFirstResponder() -> Bool {
            cancel()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording else { return super.performKeyEquivalent(with: event) }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == kVK_Escape { cancel(); return }
            guard let shortcut = GlobalShortcut(event: event) else {
                warn("Use Control, Option or Shift-Command with a letter or number. Escape cancels.")
                return
            }
            guard !(recorder?.conflicts.contains(where: { shortcut.conflicts(with: $0) }) ?? false) else {
                warn("Fold already uses this shortcut. Choose another combination.")
                return
            }
            recorder?.warn(nil)
            recorder?.apply(shortcut)
            finish()
            if recorder?.isAvailable() == false {
                announce("Shortcut unavailable. Choose a shortcut that another app isn’t using.")
            } else {
                announce("Shortcut saved.")
            }
        }
    }
}
