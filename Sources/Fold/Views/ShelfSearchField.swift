import AppKit
import SwiftUI

final class ShelfSearchTextField: NSTextField {
    var allowsKeyFocus = true

    override func becomeFirstResponder() -> Bool {
        guard allowsKeyFocus else { return false }
        return super.becomeFirstResponder()
    }
}

enum ShelfKeyboard {
    static func restoreAfterBoardCreation(in window: NSWindow?) {
        guard let window else { return }
        refuseSearchKeyView(in: window.contentView)
        window.makeFirstResponder(nil)
    }

    private static func refuseSearchKeyView(in view: NSView?) {
        guard let view else { return }
        if let field = view as? NSTextField, field.accessibilityLabel() == "Search" {
            field.refusesFirstResponder = true
        }
        for child in view.subviews {
            refuseSearchKeyView(in: child)
        }
    }
}

struct ShelfSearchField: NSViewRepresentable {
    @Binding var query: String
    let focusRequest: Int
    var allowsKeyFocus = true
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ShelfSearchTextField {
        let field = ShelfSearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search")
        field.allowsKeyFocus = allowsKeyFocus
        field.refusesFirstResponder = !allowsKeyFocus
        return field
    }

    func updateNSView(_ field: ShelfSearchTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        applyInk(field)
        if field.stringValue != query { field.stringValue = query }
        field.allowsKeyFocus = allowsKeyFocus
        guard allowsKeyFocus else {
            field.refusesFirstResponder = true
            if let window = field.window, window.firstResponder === field || field.currentEditor() != nil {
                window.makeFirstResponder(nil)
            }
            return
        }
        guard coordinator.lastFocusRequest != focusRequest else { return }
        coordinator.lastFocusRequest = focusRequest
        field.refusesFirstResponder = false
        DispatchQueue.main.async {
            guard let window = field.window else { return }
            field.refusesFirstResponder = false
            window.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
    }

    private func applyInk(_ field: NSTextField) {
        let ink = GlassInk.nsColor(matching: field.effectiveAppearance)
        field.textColor = ink
        field.placeholderAttributedString = NSAttributedString(
            string: "Search",
            attributes: [.foregroundColor: ink, .font: NSFont.systemFont(ofSize: 13)]
        )
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ShelfSearchField
        var lastFocusRequest = 0
        init(_ parent: ShelfSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.submit()
            return true
        }
    }
}

extension GlassInk {
    @MainActor static func nsColor(matching appearance: NSAppearance) -> NSColor {
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let alpha: CGFloat = dark ? 1 : readableOpacity
        var ink = NSColor(srgbRed: dark ? 1 : 0, green: dark ? 1 : 0, blue: dark ? 1 : 0, alpha: alpha)
        appearance.performAsCurrentDrawingAppearance {
            if let resolved = NSColor.labelColor.usingColorSpace(.sRGB) {
                ink = NSColor(
                    srgbRed: resolved.redComponent,
                    green: resolved.greenComponent,
                    blue: resolved.blueComponent,
                    alpha: alpha
                )
            }
        }
        return ink
    }
}
