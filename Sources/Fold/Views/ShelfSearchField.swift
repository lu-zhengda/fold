import AppKit
import SwiftUI

struct ShelfSearchField: NSViewRepresentable {
    @Binding var query: String
    let focusRequest: Int
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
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
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        applyInk(field)
        if field.stringValue != query { field.stringValue = query }
        guard coordinator.lastFocusRequest != focusRequest else { return }
        coordinator.lastFocusRequest = focusRequest
        DispatchQueue.main.async {
            guard let window = field.window else { return }
            window.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
    }

    private func applyInk(_ field: NSTextField) {
        var ink = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: GlassInk.readableOpacity)
        field.effectiveAppearance.performAsCurrentDrawingAppearance {
            ink = GlassInk.nsColor
        }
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
    @MainActor static var nsColor: NSColor {
        let resolved = NSColor.labelColor.usingColorSpace(.sRGB)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        if let resolved, resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: readableOpacity)
        }
        return NSColor(srgbRed: 0, green: 0, blue: 0, alpha: readableOpacity)
    }
}
