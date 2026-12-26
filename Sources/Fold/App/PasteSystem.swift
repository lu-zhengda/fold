import AppKit
import Carbon

/// The system calls behind automatic pasting. Tests replace them so no key press reaches another app.
@MainActor
struct PasteSystem {
    var frontmostApp: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    var isTrusted: () -> Bool = { AXIsProcessTrusted() }
    var postPaste: (NSRunningApplication) -> Bool = { app in
        let source = CGEventSource(stateID: .privateState)
        let events = [true, false].compactMap {
            CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: $0)
        }
        guard events.count == 2 else { return false }
        for event in events {
            event.flags = .maskCommand
            event.postToPid(app.processIdentifier)
        }
        return true
    }
    var openLink: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var revealFiles: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var returnFocus: (NSRunningApplication?) -> Void = { target in
        if NSApp.isActive {
            if let target, !target.isTerminated {
                NSApp.yieldActivation(to: target)
                target.activate(from: .current, options: [])
            }
            NSApp.hide(nil)
        }
    }
}
