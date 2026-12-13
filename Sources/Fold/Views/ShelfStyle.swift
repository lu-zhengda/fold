import SwiftUI

extension ClipKind {
    var title: String {
        switch self {
        case .files: "Files"
        default: rawValue.capitalized
        }
    }
}

extension Clip {
    var listTitle: String {
        if let customName { return customName }
        if let privateKind { return privateKind.title }
        if kind == .link, let url = URL(string: preview.trimmingCharacters(in: .whitespacesAndNewlines)) {
            let parts = url.pathComponents.filter { $0 != "/" }
            if url.host?.lowercased() == "github.com", parts.count >= 4,
               ["pull", "issues"].contains(parts[2]), Int(parts[3]) != nil {
                return "\(parts[1]) · \(parts[2] == "pull" ? "Pull request" : "Issue") #\(parts[3])"
            }
            if let last = parts.last, !last.isEmpty {
                return "\(last.prefix(100)) · \(detail)"
            }
            return detail
        }
        let first = preview.drop(while: \.isNewline).prefix(160).prefix(while: { !$0.isNewline })
        return first.isEmpty ? kind.title : String(first)
    }

    var ageText: String {
        let now = Date()
        return now.timeIntervalSince(date) < 5 ? "Now" : Self.relativeTime.localizedString(for: date, relativeTo: now)
    }

    private static let relativeTime: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    func rowDescription(for search: ClipQuery, repeated: Bool) -> String {
        if let privateKind {
            return customName == nil ? source : "\(source) · \(privateKind.title)"
        }
        let body = kind == .link ? String(preview.prefix { $0 != "?" && $0 != "#" }) : recognizedText ?? preview
        if let snippet = search.snippet(in: body, excluding: listTitle) { return snippet }
        if repeated, let second = body.split(maxSplits: 2, whereSeparator: \.isNewline).dropFirst().first {
            return String(second.prefix(120))
        }
        if kind == .image || kind == .files || kind == .link { return "\(source) · \(detail)" }
        return source
    }

    var supportsPlainText: Bool { kind != .image && kind != .files }

    static func insertionTitle(canPaste: Bool, destination: String?) -> String {
        guard canPaste else { return "Copy" }
        guard let destination, !destination.isEmpty else { return "Paste" }
        return "Paste into \(destination)"
    }

    var swatch: Color {
        var hex = String(preview.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        let rgb = UInt32(hex, radix: 16) ?? 0
        return Color(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
