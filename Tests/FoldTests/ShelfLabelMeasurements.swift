import AppKit
@testable import Fold

extension ShelfLabel {
    static func uiFont(size: CGFloat, emphasized: Bool) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: emphasized ? .semibold : .regular)
    }

    static func measure(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    static func fitting(_ text: String, width: CGFloat, font: NSFont) -> String {
        let options = candidates(text)
        for option in options where measure(option, font: font) <= max(width, 1) {
            return option
        }
        return options.last ?? display(text)
    }

    static func fittingURL(_ url: String, width: CGFloat, font: NSFont) -> String {
        let full = display(url)
        let parts = url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").split(separator: "/").map(String.init)
        var candidates = [full]
        if parts.count > 2 {
            candidates.append(display("\(parts[0])/…/\(parts[parts.count - 1])"))
        }
        if let host = parts.first {
            candidates.append(display(host))
        }
        for candidate in candidates where measure(candidate, font: font) <= width {
            return candidate
        }
        return candidates.last ?? full
    }

    static func laidOutLines(_ text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> [String] {
        lineFragments(for: text, font: font, width: width, lineLimit: lineLimit).map { fragment in
            fragment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    static func wrapsOnlyAtSpaces(_ text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> Bool {
        let starts = lineFragments(for: text, font: font, width: width, lineLimit: lineLimit).map(\.start)
        let utf16 = text.utf16
        for start in starts.dropFirst() {
            guard start > 0, start <= utf16.count else { return false }
            let index = utf16.index(utf16.startIndex, offsetBy: start)
            let prior = utf16.index(before: index)
            if utf16[prior] != 32 { return false }
        }
        return true
    }

    private struct LineFragment {
        var start: Int
        var text: String
    }

    private static func lineFragments(for text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> [LineFragment] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.hyphenationFactor = 0
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = lineLimit
        container.lineBreakMode = .byWordWrapping
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let glyphRange = layout.glyphRange(for: container)
        var fragments: [LineFragment] = []
        layout.enumerateLineFragments(forGlyphRange: glyphRange) { _, _, _, range, _ in
            let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            guard characters.length > 0 else { return }
            fragments.append(LineFragment(start: characters.location, text: (text as NSString).substring(with: characters)))
        }
        return fragments
    }
}
