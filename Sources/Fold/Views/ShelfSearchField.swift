import AppKit
import SwiftUI

enum ShelfKeyboard {
    static func restoreAfterBoardCreation(in window: NSWindow?) {
        window?.makeFirstResponder(nil)
    }
}

final class ShelfSearchTextField: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        refusesFirstResponder = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        refusesFirstResponder = true
    }

    override func mouseDown(with event: NSEvent) {
        refusesFirstResponder = false
        super.mouseDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { refusesFirstResponder = true }
        return resigned
    }
}

struct ShelfSearchField: NSViewRepresentable {
    @Binding var query: String
    let focusRequest: Int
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
        return field
    }

    func updateNSView(_ field: ShelfSearchTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        applyInk(field)
        if field.stringValue != query { field.stringValue = query }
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
