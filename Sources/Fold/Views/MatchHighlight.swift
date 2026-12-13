import SwiftUI

extension ClipQuery {
    func highlighted(_ text: String, onAccent: Bool) -> AttributedString {
        var result = AttributedString(text)
        guard !raw.isEmpty else { return result }
        let color = onAccent ? Color.black.opacity(0.22) : Color.yellow.opacity(0.35)
        let end = text.index(text.startIndex, offsetBy: 32_768, limitedBy: text.endIndex) ?? text.endIndex
        var remaining = 256
        for needle in highlights where remaining > 0 {
            var start = text.startIndex
            while remaining > 0, start < end,
                  let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: start..<end),
                  range.upperBound > start {
                if let lower = AttributedString.Index(range.lowerBound, within: result),
                   let upper = AttributedString.Index(range.upperBound, within: result) {
                    result[lower..<upper].backgroundColor = color
                    result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
                }
                start = range.upperBound
                remaining -= 1
            }
            if start == text.startIndex, let match = Self.nearbyRange(needle, in: text),
               let lower = AttributedString.Index(match.lowerBound, within: result),
               let upper = AttributedString.Index(match.upperBound, within: result) {
                result[lower..<upper].backgroundColor = color
                result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
                remaining -= 1
            }
        }
        return result
    }
}
