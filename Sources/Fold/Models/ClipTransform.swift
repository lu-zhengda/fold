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

    static let maxDiscoveryBytes = 1_048_576

    static func available(for kind: ClipKind, text: String) -> [ClipTransform] {
        guard !text.isEmpty, text.utf8.count <= maxDiscoveryBytes else { return [] }
        switch kind {
        case .files, .image: return []
        case .color: return ClipColor.parse(text) == nil ? [] : [.colorRGB, .colorHSL, .colorSwiftUI]
        case .link:
            guard webURL(text) != nil else { return [] }
            return cleanLink(text) == nil ? [.markdownLink] : [.cleanLink, .markdownLink]
        case .text, .code: break
        }

        var actions: [ClipTransform] = []
        if isValidJSON(text) {
            if let pretty = formatValidatedJSON(text, pretty: true), pretty != text { actions.append(.prettyJSON) }
            if let compact = formatValidatedJSON(text, pretty: false), compact != text { actions.append(.minifyJSON) }
        }
        if text.contains("%"), applyText(.decodeURL, to: text) != nil { actions.append(.decodeURL) }
        if decodeBase64(text) != nil { actions.append(.decodeBase64) }
        if let trimmed = applyText(.trimWhitespace, to: text), trimmed != text { actions.append(.trimWhitespace) }
        if let single = applyText(.singleLine, to: text), single != text { actions.append(.singleLine) }
        if let (lines, _) = splitLines(text) {
            let normalized = text.contains("\r") || text.contains("\r\n")
            if normalized || zip(lines, lines.dropFirst()).contains(where: { $0.localizedStandardCompare($1) == .orderedDescending }) {
                actions.append(.sortLines)
            }
            if normalized || Set(lines).count < lines.count { actions.append(.removeDuplicateLines) }
        }
        if text.localizedUppercase != text { actions.append(.uppercase) }
        if text.localizedLowercase != text { actions.append(.lowercase) }
        if text.localizedCapitalized != text { actions.append(.titleCase) }
        if text.rangeOfCharacter(from: CharacterSet.urlQueryAllowed.inverted) != nil { actions.append(.encodeURL) }
        actions.append(.encodeBase64)
        return actions
    }

    static func webURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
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
        guard let url = webURL(trimmed), let host = url.host,
              var components = URLComponents(string: trimmed),
              let query = components.percentEncodedQuery else { return nil }
        let fields = query.split(separator: "&", omittingEmptySubsequences: false)
        let kept = fields.filter { field in
            let name = field.prefix { $0 != "=" }
            return !isTrackingParameter(name.removingPercentEncoding ?? String(name), host: host)
        }
        guard kept.count < fields.count else { return nil }
        components.percentEncodedQuery = kept.isEmpty ? nil : kept.joined(separator: "&")
        return components.string
    }

    static func markdownLink(url raw: String, title: String) -> String? {
        guard let parsed = webURL(raw), let host = parsed.host else { return nil }
        let collapsed = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let labelSource = collapsed.isEmpty ? host : collapsed
        let escaped = labelSource
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        let destination = parsed.absoluteString
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
        return "[\(escaped)](\(destination))"
    }

    static func filePaths(from payload: Payload) -> String? {
        let paths = FileClips.resolvedURLs(in: payload).map(\.path)
        guard !paths.isEmpty else { return nil }
        return paths.joined(separator: "\n")
    }

    static func extractVerificationCode(from text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        var candidates = Set<String>()
        if let expression = verificationCodeCandidateExpression {
            for match in expression.matches(in: text, range: range) {
                guard let capture = Range(match.range, in: text) else { continue }
                candidates.insert(String(text[capture]).filter(\.isNumber))
                if candidates.count > 1 { return nil }
            }
        }
        guard candidates.count == 1, let candidate = candidates.first else { return nil }
        for expression in verificationCodeExpressions {
            guard let match = expression.firstMatch(in: text, range: range),
                  match.numberOfRanges > 1,
                  let capture = Range(match.range(at: 1), in: text) else { continue }
            let digits = String(text[capture]).filter(\.isNumber)
            if digits == candidate { return digits }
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
        case .prettyJSON, .minifyJSON:
            guard isValidJSON(text) else { return nil }
            return formatValidatedJSON(text, pretty: transform == .prettyJSON)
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
        guard let (lines, trailingNewline) = splitLines(text) else { return nil }
        let updated = transform(lines).joined(separator: "\n")
        return trailingNewline ? updated + "\n" : updated
    }

    private static func splitLines(_ text: String) -> ([String], Bool)? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard normalized.contains("\n") else { return nil }
        let trailingNewline = normalized.hasSuffix("\n")
        let body = trailingNewline ? String(normalized.dropLast()) : normalized
        let lines = body.components(separatedBy: "\n")
        guard lines.count > 1 else { return nil }
        return (lines, trailingNewline)
    }

    private static func isValidJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
                (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data, options: [])) != nil else { return false }
        return true
    }

    private static func isJSONWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    /// Reformats validated JSON by editing only whitespace outside strings so numbers, key order, duplicates and escapes stay verbatim.
    private static func formatValidatedJSON(_ text: String, pretty: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let bytes = Array(trimmed.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(pretty ? bytes.count + bytes.count / 4 : bytes.count)
        var inString = false
        var escaped = false
        var depth = 0
        var index = 0

        func appendIndent(_ level: Int) {
            for _ in 0..<(level * 2) { output.append(0x20) }
        }

        func nextNonWhitespaceByte(after position: Int) -> UInt8? {
            var cursor = position + 1
            while cursor < bytes.count, isJSONWhitespace(bytes[cursor]) { cursor += 1 }
            return cursor < bytes.count ? bytes[cursor] : nil
        }

        while index < bytes.count {
            let byte = bytes[index]
            if inString {
                output.append(byte)
                if escaped {
                    escaped = false
                } else if byte == 0x5C {
                    escaped = true
                } else if byte == 0x22 {
                    inString = false
                }
                index += 1
                continue
            }
            if isJSONWhitespace(byte) {
                index += 1
                continue
            }
            switch byte {
            case 0x22:
                inString = true
                output.append(byte)
            case 0x7B, 0x5B:
                output.append(byte)
                let closing: UInt8 = byte == 0x7B ? 0x7D : 0x5D
                if nextNonWhitespaceByte(after: index) == closing {
                    while index + 1 < bytes.count, isJSONWhitespace(bytes[index + 1]) { index += 1 }
                    index += 1
                    output.append(closing)
                } else if pretty {
                    depth += 1
                    output.append(0x0A)
                    appendIndent(depth)
                }
            case 0x7D, 0x5D:
                if pretty {
                    depth = max(0, depth - 1)
                    output.append(0x0A)
                    appendIndent(depth)
                }
                output.append(byte)
            case 0x2C:
                output.append(byte)
                if pretty {
                    output.append(0x0A)
                    appendIndent(depth)
                }
            case 0x3A:
                output.append(byte)
                if pretty { output.append(0x20) }
            default:
                output.append(byte)
            }
            index += 1
        }
        return String(bytes: output, encoding: .utf8)
    }

    private static func decodeBase64(_ text: String) -> String? {
        guard text.utf8.allSatisfy({ $0 >= 128 || isBase64Byte($0) || $0 == 32 || (9...13).contains($0) }) else { return nil }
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

    private static func isTrackingParameter(_ name: String, host: String) -> Bool {
        let lower = name.lowercased()
        if lower == "si" { return stripsShareIdentifier(for: host) }
        if trackingParameters.contains(lower) { return true }
        return trackingPrefixes.contains { lower.hasPrefix($0) }
    }

    private static func stripsShareIdentifier(for host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return shareIdentifierDomains.contains { domain in
            normalized == domain || normalized.hasSuffix("." + domain)
        }
    }

    private static let shareIdentifierDomains = [
        "youtube.com", "youtu.be", "youtube-nocookie.com",
        "spotify.com", "spoti.fi"
    ]

    private static let trackingPrefixes = [
        "utm_", "mc_", "oly_", "vero_", "_hs", "hsa_"
    ]

    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid",
        "igshid", "spm", "mkt_tok", "ref_src", "ref_url", "s_cid",
        "wickedid", "twclid", "ttclid", "li_fat_id", "scid", "s_kwcid",
        "cmpid", "icid", "rb_clickid", "guccounter", "guce_referrer",
        "guce_referrer_sig", "_openstat"
    ]

    private static let percentEncodingExpression = try? NSRegularExpression(pattern: "%[0-9A-Fa-f]{2}")

    private static let codeTokenPattern = #"(?:(?<![0-9-])[0-9]{3}[ -][0-9]{3}(?![0-9-])|(?<![0-9])[0-9]{4,8}(?![0-9]))"#

    private static let verificationCodeCandidateExpression = try? NSRegularExpression(pattern: codeTokenPattern)

    private static let verificationCodeExpressions: [NSRegularExpression] = [
        #"^\s*([0-9]{6}|[0-9]{3}[ -][0-9]{3}|[0-9]{8})\s*$"#,
        #"\b(?:verification|security|confirmation|one[- ]time|login|authentication|2fa|otp|passcode)\b[^\r\n0-9]{0,32}("# + codeTokenPattern + #")"#,
        #"("# + codeTokenPattern + #")[^\r\n0-9]{0,24}\b(?:verification|security|one[- ]time|login|2fa|otp|passcode)\b"#,
        #"(?m)^\s*("# + codeTokenPattern + #")\s*$"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}
