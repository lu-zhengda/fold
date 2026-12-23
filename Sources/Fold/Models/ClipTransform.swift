import AppKit
import Foundation
import SwiftUI

struct ClipColor: Equatable {
    let red: Int
    let green: Int
    let blue: Int

    static func parse(_ raw: String) -> ClipColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        var hex = String(trimmed.dropFirst())
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard hex.count == 6, hex.utf8.allSatisfy({ byte in
            (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
        }), let rgb = UInt32(hex, radix: 16) else { return nil }
        return ClipColor(
            red: Int((rgb >> 16) & 0xFF),
            green: Int((rgb >> 8) & 0xFF),
            blue: Int(rgb & 0xFF)
        )
    }

    var swiftUIColor: Color {
        Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    var rgbString: String {
        "rgb(\(red), \(green), \(blue))"
    }

    var hslString: String {
        let r = Double(red) / 255
        let g = Double(green) / 255
        let b = Double(blue) / 255
        let maxValue = max(r, g, b)
        let minValue = min(r, g, b)
        let delta = maxValue - minValue
        let lightness = (maxValue + minValue) / 2
        let saturation: Double
        let hue: Double
        if delta == 0 {
            saturation = 0
            hue = 0
        } else {
            saturation = delta / (1 - abs(2 * lightness - 1))
            let rawHue: Double
            if maxValue == r {
                let offset = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                rawHue = offset < 0 ? offset + 6 : offset
            } else if maxValue == g {
                rawHue = (b - r) / delta + 2
            } else {
                rawHue = (r - g) / delta + 4
            }
            hue = rawHue * 60
        }
        let h = Int(hue.rounded()) % 360
        let s = Int((saturation * 100).rounded())
        let l = Int((lightness * 100).rounded())
        return "hsl(\(h), \(s)%, \(l)%)"
    }

    var swiftUIString: String {
        String(
            format: "Color(red: %.3f, green: %.3f, blue: %.3f)",
            locale: Locale(identifier: "en_US_POSIX"),
            Double(red) / 255,
            Double(green) / 255,
            Double(blue) / 255
        )
    }
}

enum ClipTransform: String, CaseIterable, Equatable {
    case plainText
    case recognizedText
    case cleanLink
    case markdownLink
    case filePath
    case colorRGB
    case colorHSL
    case colorSwiftUI
    case verificationCode
    case prettyJSON
    case minifyJSON
    case decodeURL
    case decodeBase64
    case trimWhitespace
    case singleLine
    case sortLines
    case removeDuplicateLines
    case uppercase
    case lowercase
    case titleCase
    case encodeURL
    case encodeBase64

    var title: String {
        switch self {
        case .plainText: "Plain Text"
        case .recognizedText: "Text from Image"
        case .cleanLink: "Clean Link"
        case .markdownLink: "Markdown Link"
        case .filePath: "File Path"
        case .colorRGB: "RGB"
        case .colorHSL: "HSL"
        case .colorSwiftUI: "SwiftUI Color"
        case .verificationCode: "Code Only"
        case .prettyJSON: "Format JSON"
        case .minifyJSON: "Minify JSON"
        case .decodeURL: "Decode URL"
        case .decodeBase64: "Decode Base64"
        case .trimWhitespace: "Trim Whitespace"
        case .singleLine: "Single Line"
        case .sortLines: "Sort Lines"
        case .removeDuplicateLines: "Remove Duplicate Lines"
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .encodeURL: "Encode URL"
        case .encodeBase64: "Encode Base64"
        }
    }

    var symbol: String {
        switch self {
        case .plainText: "textformat"
        case .recognizedText: "text.viewfinder"
        case .cleanLink: "sparkles"
        case .markdownLink: "doc.plaintext"
        case .filePath: "folder"
        case .colorRGB, .colorHSL, .colorSwiftUI: "paintpalette"
        case .verificationCode: "number"
        case .prettyJSON, .minifyJSON: "curlybraces"
        case .decodeURL, .encodeURL: "link"
        case .decodeBase64, .encodeBase64: "chevron.left.forwardslash.chevron.right"
        case .trimWhitespace: "scissors"
        case .singleLine: "text.line.first.and.arrowtriangle.forward"
        case .sortLines: "arrow.up.arrow.down"
        case .removeDuplicateLines: "line.3.horizontal.decrease"
        case .uppercase, .lowercase, .titleCase: "textformat.size"
        }
    }

    /// Returns contextual text transforms that change the preview. Never inspects private clips.
    static func availableTextTransforms(for clip: Clip) -> [ClipTransform] {
        guard !clip.isPrivate, clip.kind == .text || clip.kind == .code else { return [] }
        let text = clip.preview
        guard !text.isEmpty else { return [] }
        let candidates: [ClipTransform] = [
            .prettyJSON,
            .minifyJSON,
            .decodeURL,
            .decodeBase64,
            .trimWhitespace,
            .singleLine,
            .sortLines,
            .removeDuplicateLines,
            .uppercase,
            .lowercase,
            .titleCase,
            .encodeURL,
            .encodeBase64
        ]
        return candidates.filter { transform in
            guard let output = applyText(transform, to: text) else { return false }
            return output != text
        }
    }

    static func canCleanLink(_ raw: String) -> Bool {
        cleanLink(raw) != nil
    }

    /// Applies the requested transform non-destructively to a decrypted payload.
    static func apply(_ transform: ClipTransform, to payload: Payload, clip: Clip) -> String? {
        switch transform {
        case .plainText:
            return Clipboard.plainText(payload)
        case .recognizedText:
            guard !clip.isPrivate, let text = clip.recognizedText,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return text
        case .cleanLink:
            guard let text = Clipboard.plainText(payload) else { return nil }
            return cleanLink(text)
        case .markdownLink:
            guard let text = Clipboard.plainText(payload) else { return nil }
            return markdownLink(url: text, title: clip.customName ?? clip.listTitle)
        case .filePath:
            return filePaths(from: payload)
        case .colorRGB:
            guard let text = Clipboard.plainText(payload), let color = ClipColor.parse(text) else { return nil }
            return color.rgbString
        case .colorHSL:
            guard let text = Clipboard.plainText(payload), let color = ClipColor.parse(text) else { return nil }
            return color.hslString
        case .colorSwiftUI:
            guard let text = Clipboard.plainText(payload), let color = ClipColor.parse(text) else { return nil }
            return color.swiftUIString
        case .verificationCode:
            guard let text = Clipboard.plainText(payload) else { return nil }
            return extractVerificationCode(from: text)
        default:
            guard let text = Clipboard.plainText(payload) else { return nil }
            return applyText(transform, to: text)
        }
    }

    static func cleanLink(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let items = components.queryItems, !items.isEmpty else { return nil }
        let kept = items.filter { !isTrackingParameter($0.name) }
        guard kept.count < items.count else { return nil }
        components.queryItems = kept.isEmpty ? nil : kept
        guard let result = components.string, result != trimmed else { return nil }
        return result
    }

    static func markdownLink(url raw: String, title: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = parsed.host, !host.isEmpty else { return nil }
        let collapsed = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let labelSource = collapsed.isEmpty ? host : collapsed
        let escaped = labelSource
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        return "[\(escaped)](\(trimmed))"
    }

    static func filePaths(from payload: Payload) -> String? {
        let key = NSPasteboard.PasteboardType.fileURL.rawValue
        let paths = payload.items.compactMap { item -> String? in
            guard let data = item[key],
                  let url = URL(dataRepresentation: data, relativeTo: nil),
                  url.isFileURL else { return nil }
            return url.path
        }
        guard !paths.isEmpty else { return nil }
        return paths.joined(separator: "\n")
    }

    static func extractVerificationCode(from text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for expression in verificationCodeExpressions {
            guard let match = expression.firstMatch(in: text, range: range),
                  match.numberOfRanges > 1,
                  let capture = Range(match.range(at: 1), in: text) else { continue }
            let digits = String(text[capture]).filter(\.isNumber)
            if (4...10).contains(digits.count) { return digits }
        }
        return nil
    }

    private static func applyText(_ transform: ClipTransform, to text: String) -> String? {
        switch transform {
        case .trimWhitespace:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .singleLine:
            let joined = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return joined.isEmpty ? nil : joined
        case .sortLines:
            return transformLines(text) { lines in
                lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            }
        case .removeDuplicateLines:
            return transformLines(text) { lines in
                var seen = Set<String>()
                return lines.filter { seen.insert($0).inserted }
            }
        case .prettyJSON:
            return formatJSON(text, pretty: true)
        case .minifyJSON:
            return formatJSON(text, pretty: false)
        case .uppercase:
            return text.localizedUppercase
        case .lowercase:
            return text.localizedLowercase
        case .titleCase:
            return text.localizedCapitalized
        case .decodeURL:
            guard let expression = percentEncodingExpression,
                  expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil,
                  let decoded = text.removingPercentEncoding, decoded != text else { return nil }
            return decoded
        case .encodeURL:
            return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        case .decodeBase64:
            return decodeBase64(text)
        case .encodeBase64:
            return Data(text.utf8).base64EncodedString()
        default:
            return nil
        }
    }

    private static func transformLines(_ text: String, _ transform: ([String]) -> [String]) -> String? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard normalized.contains("\n") else { return nil }
        let trailingNewline = normalized.hasSuffix("\n")
        let body = trailingNewline ? String(normalized.dropLast()) : normalized
        let lines = body.components(separatedBy: "\n")
        guard lines.count > 1 else { return nil }
        let updated = transform(lines).joined(separator: "\n")
        return trailingNewline ? updated + "\n" : updated
    }

    private static func formatJSON(_ text: String, pretty: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
                (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else { return nil }
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        guard let output = try? JSONSerialization.data(withJSONObject: object, options: options),
              let formatted = String(data: output, encoding: .utf8) else { return nil }
        return formatted
    }

    private static func decodeBase64(_ text: String) -> String? {
        let compact = text.filter { !$0.isWhitespace }
        guard compact.count >= 4, compact.count % 4 != 1,
              compact.utf8.allSatisfy(isBase64Byte) else { return nil }
        var normalized = compact
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder != 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: normalized),
              !data.isEmpty,
              let decoded = String(data: data, encoding: .utf8),
              decoded != text,
              decoded.unicodeScalars.allSatisfy(isPrintableTextScalar) else { return nil }
        return decoded
    }

    private static func isBase64Byte(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) ||
            byte == 43 || byte == 47 || byte == 61 || byte == 45 || byte == 95
    }

    private static func isPrintableTextScalar(_ scalar: UnicodeScalar) -> Bool {
        scalar == "\t" || scalar == "\n" || scalar == "\r" ||
            (!CharacterSet.controlCharacters.contains(scalar) && scalar.value != 0xFFFD)
    }

    private static func isTrackingParameter(_ name: String) -> Bool {
        let lower = name.lowercased()
        if trackingParameters.contains(lower) { return true }
        return trackingPrefixes.contains { lower.hasPrefix($0) }
    }

    private static let trackingPrefixes = [
        "utm_", "mc_", "oly_", "vero_", "_hs", "hsa_"
    ]

    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid",
        "igshid", "si", "spm", "mkt_tok", "ref_src", "ref_url", "s_cid",
        "wickedid", "twclid", "ttclid", "li_fat_id", "scid", "s_kwcid",
        "cmpid", "icid", "rb_clickid", "guccounter", "guce_referrer",
        "guce_referrer_sig", "_openstat"
    ]

    private static let percentEncodingExpression = try? NSRegularExpression(pattern: "%[0-9A-Fa-f]{2}")

    private static let verificationCodeExpressions: [NSRegularExpression] = [
        #"^\s*([0-9]{6}|[0-9]{3}[ -][0-9]{3}|[0-9]{8})\s*$"#,
        #"\b(?:verification|security|confirmation|one[- ]time|login|authentication|2fa|otp|passcode)\b[^\r\n0-9]{0,32}([0-9][0-9 -]{2,10}[0-9])\b"#,
        #"\b([0-9]{4,8})\b[^\r\n0-9]{0,24}\b(?:verification|security|one[- ]time|login|2fa|otp|passcode)\b"#,
        #"(?m)^\s*([0-9]{4,8}|[0-9]{3}[ -][0-9]{3})\s*$"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}
