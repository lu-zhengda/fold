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
        button.target = button
        button.action = #selector(RecorderButton.begin)
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.recorder = self
        button.setAccessibilityLabel(label)
        button.refresh()
    }

    static func dismantleNSView(_ button: RecorderButton, coordinator: ()) { button.finish() }

    final class RecorderButton: NSButton {
        var recorder: ShortcutRecorder?
        private var recording = false

        override var acceptsFirstResponder: Bool { true }

        func refresh() {
            title = recording ? "Press shortcut…" : (recorder?.shortcut?.label ?? "Record…")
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
