import AppKit
import SwiftUI

private final class FloatingStackPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages the non-activating floating Paste Stack window without stealing focus from the destination app.
@MainActor
final class PasteStackPanelController {
    private var panel: FloatingStackPanel?
    private var hasPositioned = false

    var isVisible: Bool { panel?.isVisible == true }
    var panelCanBecomeKey: Bool { panel?.canBecomeKey == true }
    var panelFrame: NSRect? { panel?.frame }

    func sync(
        store: ShelfStore,
        canPaste: @escaping () -> Bool,
        pasteEntry: @escaping (PasteStackEntry, Bool) -> Void,
        pasteNext: @escaping (Bool) -> Void
    ) {
        guard store.pasteStack.isActive || store.stackNotice != nil else {
            hide()
            return
        }
        let targetHeight = PasteStackChrome.panelHeight(entryCount: store.stackEntries.count, notice: store.stackNotice != nil)
        let targetWidth = PasteStackChrome.width
        let panel = ensurePanel(store: store, canPaste: canPaste, pasteEntry: pasteEntry, pasteNext: pasteNext)
        if !hasPositioned {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let bounds = screen?.visibleFrame {
                let x = bounds.maxX - targetWidth - 20
                let y = bounds.maxY - targetHeight - 28
                panel.setFrame(NSRect(x: x, y: y, width: targetWidth, height: targetHeight), display: true)
            }
            hasPositioned = true
        } else {
            let current = panel.frame
            let screen = panel.screen ?? NSScreen.main
            let top = current.maxY
            var next = NSRect(x: current.origin.x, y: top - targetHeight, width: targetWidth, height: targetHeight)
            if let bounds = screen?.visibleFrame {
                next.origin.x = min(max(bounds.minX + 12, next.origin.x), bounds.maxX - targetWidth - 12)
                next.origin.y = min(max(bounds.minY + 12, next.origin.y), bounds.maxY - targetHeight - 12)
            }
            if abs(current.height - next.height) > 0.5 || abs(current.width - next.width) > 0.5 {
                panel.setFrame(next, display: true)
            }
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
        hasPositioned = false
    }

    private func ensurePanel(
        store: ShelfStore,
        canPaste: @escaping () -> Bool,
        pasteEntry: @escaping (PasteStackEntry, Bool) -> Void,
        pasteNext: @escaping (Bool) -> Void
    ) -> FloatingStackPanel {
        if let panel { return panel }
        let created = FloatingStackPanel(
            contentRect: NSRect(x: 0, y: 0, width: PasteStackChrome.width, height: PasteStackChrome.panelHeight(entryCount: 0)),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.title = "Fold Paste Stack"
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        created.backgroundColor = .clear
        created.isOpaque = false
        created.hasShadow = false
        created.hidesOnDeactivate = false
        created.isReleasedWhenClosed = false
        created.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: PasteStackView(
            store: store,
            canPaste: canPaste,
            pasteEntry: pasteEntry,
            pasteNext: pasteNext
        ))
        /// The panel is sized from the store. Otherwise the rows still on screen keep it from shrinking.
        host.sizingOptions = []
        created.contentView = host
        panel = created
        return created
    }
}
