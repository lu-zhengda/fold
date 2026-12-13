import AppKit
import SwiftUI

/// A nonactivating acknowledgement that contains no clipboard text.
@MainActor
final class ClipboardFeedback {
    private var panel: NSPanel?
    private var dismiss: Task<Void, Never>?

    func show(_ message: String) {
        guard let bounds = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main)?.visibleFrame else { return }
        panel?.orderOut(nil)
        dismiss?.cancel()
        let view = NSHostingView(rootView: Text(message)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule()))
        let size = view.fittingSize
        let rect = NSRect(x: bounds.midX - size.width / 2, y: bounds.minY + 64, width: size.width, height: size.height)
        let hud = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.ignoresMouseEvents = true
        hud.hidesOnDeactivate = false
        hud.level = .floating
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hud.contentView = view
        hud.orderFrontRegardless()
        panel = hud
        NSAccessibility.post(element: hud, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
        dismiss = Task { [weak self] in
            try? await Task.sleep(for: .seconds(message.count > 12 ? 2.6 : 1.1))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.panel = nil
        }
    }
}
