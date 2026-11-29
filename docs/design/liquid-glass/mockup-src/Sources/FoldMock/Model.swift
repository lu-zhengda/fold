import SwiftUI

// Sample data mirroring Fold's Clip model (kind, listTitle, source, detail, age, boards).
enum Kind: String { case text, link, image, files, color, code
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .files: "doc"
        case .color: "paintpalette"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct MFile { let name: String; let type: String; let value: String }

struct MClip: Identifiable {
    let id: Int
    let kind: Kind
    let title: String      // Clip.listTitle
    let source: String     // source app name (content)
    let bundle: String     // source bundle id, for its icon
    let detail: String     // Clip.detail (content)
    let age: String        // relative age (live value)
    var boards: Set<String> = []
    var body = ""
    var files: [MFile] = []
    var hex = ""
    var favorite: Bool { boards.contains("Favorites") }
}

enum Sample {
    static let history: [MClip] = [
        MClip(id: 1, kind: .image, title: "Image", source: "Screenshot", bundle: "com.apple.screenshot.launcher", detail: "2880 × 1800", age: "now"),
        MClip(id: 2, kind: .link, title: "developer.apple.com", source: "Safari", bundle: "com.apple.Safari", detail: "developer.apple.com", age: "2m",
              body: "https://developer.apple.com/design/human-interface-guidelines/materials"),
        MClip(id: 3, kind: .text, title: "Dinner moved to 7:30, same place as last time", source: "Messages", bundle: "com.apple.MobileSMS", detail: "46 characters", age: "6m",
              boards: ["Favorites"], body: "Dinner moved to 7:30, same place as last time"),
        MClip(id: 4, kind: .files, title: "Q4-report.pdf", source: "Finder", bundle: "com.apple.finder", detail: "1 file", age: "14m",
              files: [MFile(name: "Q4-report.pdf", type: "pdf", value: "PDF · 2.4 MB")]),
        MClip(id: 5, kind: .color, title: "#5E5CE6", source: "Xcode", bundle: "com.apple.dt.Xcode", detail: "HEX", age: "21m", hex: "5E5CE6"),
        MClip(id: 6, kind: .code, title: "let panel = NSPanel(contentRect: .zero, styleMask: [.borderless])", source: "Xcode", bundle: "com.apple.dt.Xcode", detail: "214 characters", age: "38m",
              boards: ["Favorites", "Snippets"],
              body: "let panel = NSPanel(contentRect: .zero, styleMask: [.borderless])\npanel.isFloatingPanel = true\npanel.hidesOnDeactivate = false\npanel.becomesKeyOnlyIfNeeded = true\npanel.level = .floating"),
        MClip(id: 7, kind: .text, title: "Order #4821 ships Tuesday", source: "Mail", bundle: "com.apple.mail", detail: "25 characters", age: "1h",
              body: "Order #4821 ships Tuesday"),
        MClip(id: 8, kind: .link, title: "www.swift.org", source: "Safari", bundle: "com.apple.Safari", detail: "www.swift.org", age: "2h",
              boards: ["Work"], body: "https://www.swift.org/documentation/"),
        MClip(id: 9, kind: .files, title: "Moodboard", source: "Finder", bundle: "com.apple.finder", detail: "3 files", age: "3h",
              boards: ["Work"],
              files: [MFile(name: "Moodboard", type: "folder", value: "Folder"), MFile(name: "glass-study.png", type: "png", value: "PNG · 1.1 MB"),
                      MFile(name: "palette.sketch", type: "sketch", value: "1.8 MB")]),
        MClip(id: 10, kind: .text, title: "Gate B12, boarding 6:40", source: "Notes", bundle: "com.apple.Notes", detail: "23 characters", age: "Yesterday",
              boards: ["Favorites"], body: "Gate B12, boarding 6:40"),
        MClip(id: 11, kind: .text, title: "Invoice #2219 paid in full", source: "Mail", bundle: "com.apple.mail", detail: "26 characters", age: "Yesterday",
              body: "Invoice #2219 paid in full"),
    ]

    static let search: [MClip] = [
        MClip(id: 21, kind: .text, title: "Invoice #4821 due Dec 5", source: "Mail", bundle: "com.apple.mail", detail: "96 characters", age: "1h",
              body: "Invoice #4821 due Dec 5\nAmount: $1,240.00\nPay to: Northwind Supply Co.\nReference: INV-4821-B"),
        MClip(id: 22, kind: .files, title: "Invoice-2026-11.pdf", source: "Finder", bundle: "com.apple.finder", detail: "1 file", age: "3h",
              files: [MFile(name: "Invoice-2026-11.pdf", type: "pdf", value: "PDF · 312 KB")]),
        MClip(id: 23, kind: .link, title: "billing.example.com", source: "Safari", bundle: "com.apple.Safari", detail: "billing.example.com", age: "Yesterday",
              body: "https://billing.example.com/invoices/4821"),
        MClip(id: 11, kind: .text, title: "Invoice #2219 paid in full", source: "Mail", bundle: "com.apple.mail", detail: "26 characters", age: "Yesterday",
              body: "Invoice #2219 paid in full"),
    ]

    static let boards = ["History", "Favorites", "Work", "Snippets"]
    static func symbol(_ board: String) -> String {
        switch board { case "History": "clock"; case "Favorites": "star"; default: "pin" }
    }
    static func on(_ board: String) -> [MClip] {
        board == "History" ? history : history.filter { $0.boards.contains(board) }
    }
}

struct PanelState {
    var board = "History"
    var query = ""
    var clips: [MClip] = Sample.history
    var selected: Int? = 1
    var hovered: Int?            // the one shared hover target for the whole panel
    var pressed = false
    var paused = false
    var canPaste = true
    // Check-only switches used to isolate fills for pixel sampling. Never off in deliverables.
    var drawHover = true
    var drawCardFill = true
}
