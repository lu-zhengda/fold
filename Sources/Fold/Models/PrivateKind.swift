import AppKit
import Foundation

enum PrivateKind: String, Codable, CaseIterable {
    case password, apiKey, privateKey, token, verificationCode, other

    var title: String {
        switch self {
        case .password: "Password"
        case .apiKey: "API key"
        case .privateKey: "Private key"
        case .token: "Access token"
        case .verificationCode: "Verification code"
        case .other: "Private clip"
        }
    }

    /// Classification protects display and indexing. Every payload is encrypted regardless of the match.
    static func classify(_ payload: Payload) -> PrivateKind? {
        for item in payload.items {
            for type in [NSPasteboard.PasteboardType.string, .URL, .html] {
                guard let bytes = item[type.rawValue], let text = String(data: bytes, encoding: .utf8) else { continue }
                if let result = classify(text) { return result }
            }
            if let text = Clipboard.richText(in: item), let result = classify(text) { return result }
        }
        guard payload.concealed == true else { return nil }
        return payload.items.contains { $0[NSPasteboard.PasteboardType.string.rawValue] != nil } ? .password : .other
    }

    static func classify(_ text: String) -> PrivateKind? {
        guard !text.isEmpty else { return nil }
        let large = text.utf8.count > 4_096 ? Data(text.lowercased().utf8) : nil
        let range = NSRange(text.startIndex..., in: text)
        for rule in rules {
            if let large, !rule.triggers.isEmpty, !rule.triggers.contains(where: { large.range(of: $0) != nil }) { continue }
            if rule.expression.firstMatch(in: text, range: range) != nil { return rule.category }
        }
        return nil
    }

    private struct Rule {
        let category: PrivateKind
        let triggers: [Data]
        let expression: NSRegularExpression

        init?(_ category: PrivateKind, _ triggers: [String], _ pattern: String) {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                assertionFailure("Invalid private clip rule")
                return nil
            }
            self.category = category
            self.triggers = triggers.map { Data($0.utf8) }
            self.expression = expression
        }
    }

    /// Each large-input shortcut is a necessary literal from its rule. The entire copy is still checked.
    private static let rules: [Rule] = {
        let codeWords = ["verification", "security", "confirmation", "one-time", "one time", "login", "authentication", "2fa", "otp", "passcode"]
        return [
            Rule(.privateKey, ["private key"], #"-----BEGIN (?:[A-Z0-9 ]{1,48} )?PRIVATE KEY-----"#),
            Rule(.apiKey, ["key", "client_secret"], #"(?:api[_-]?key|secret[_-]?key|client_secret)["']?\s*[:=]\s*["']?[^\s"']{4,}"#),
            Rule(.apiKey, ["sk-", "sk_", "rk_", "aiza", "akia", "asia"], #"\b(?:sk-(?:proj-|ant-)?[a-z0-9_-]{20,}|(?:sk|rk)_(?:live|test)_[a-z0-9]{12,}|AIza[a-z0-9_-]{32,}|(?:AKIA|ASIA)[a-z0-9]{16})\b"#),
            Rule(.token, ["gh", "github_pat_", "glpat-", "xox"], #"\b(?:gh[pousr]_|github_pat_|glpat-|xox[baprs]-)[a-z0-9_-]{12,}"#),
            Rule(.token, ["eyj"], #"\beyJ[a-z0-9_-]{6,256}\.[a-z0-9_-]{6,}\.[a-z0-9_-]{6,}"#),
            Rule(.token, ["bearer", "token", "authorization", "sessionid", "secret", "signature", "access_key"], #"(?:\bbearer\s+|(?:token|authorization|sessionid|secret|signature|access_key)["']?\s*[:=]\s*["']?)[^\s"'&]{6,}"#),
            Rule(.password, ["pass", "pwd"], #"(?:password|passwd|pwd|passphrase)["']?\s*[:=]\s*["']?[^\s"']+"#),
            Rule(.password, ["://"], #"://[^\s/@:]+:[^\s/@]+@"#),
            Rule(.verificationCode, [], #"^\s*(?:[0-9]{6}|[0-9]{3}[ -][0-9]{3}|[0-9]{8})\s*$"#),
            Rule(.verificationCode, codeWords, #"\b(?:verification|security|confirmation|one[- ]time|login|authentication|2fa|otp|passcode)\b[^\r\n0-9]{0,32}[0-9][0-9 -]{2,10}[0-9]\b"#),
            Rule(.verificationCode, codeWords, #"\b[0-9]{4,8}\b[^\r\n0-9]{0,24}\b(?:verification|security|one[- ]time|login|2fa|otp|passcode)\b"#)
        ].compactMap { $0 }
    }()
}
