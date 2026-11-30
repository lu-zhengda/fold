import AppKit

struct AppWindowFrame {
    var visible: Bool
    var frame: CGRect
}

enum PanelCloseReason {
    case resign
    case outsideClick
    case otherApp
}

@MainActor
final class PanelDismissal {
    private(set) var boardPopover = false
    private var holdUntil = Date.distantPast
    var clock: () -> Date = Date.init
    var holdInterval: TimeInterval = 0.5

    func setBoardPopover(_ open: Bool) {
        if boardPopover && !open {
            holdUntil = clock().addingTimeInterval(holdInterval)
        }
        boardPopover = open
    }

    func reset() {
        boardPopover = false
        holdUntil = .distantPast
    }

    func shouldKeepPanel(reason: PanelCloseReason, click: CGPoint?, windows: [AppWindowFrame]) -> Bool {
        switch reason {
        case .otherApp:
            return false
        case .resign:
            return boardPopover || clock() < holdUntil
        case .outsideClick:
            if boardPopover || clock() < holdUntil { return true }
            guard let click else { return false }
            return windows.contains { $0.visible && $0.frame.contains(click) }
        }
    }

    static func screenPoint(of event: NSEvent) -> CGPoint {
        guard let window = event.window else { return event.locationInWindow }
        return window.convertPoint(toScreen: event.locationInWindow)
    }
}
