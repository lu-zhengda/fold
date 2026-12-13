import Foundation

/// Rebuild only changed documents. The cache uses the same redacted fields as a one-off search.
struct ClipSearchIndex {
    private var documents: [UUID: SearchDocument] = [:]
    private(set) var repeatedTitles: Set<String> = []

    mutating func update(_ clips: [Clip]) {
        var next = [UUID: SearchDocument](minimumCapacity: clips.count)
        var titles = Set<String>()
        repeatedTitles.removeAll(keepingCapacity: true)
        for clip in clips {
            let document: SearchDocument
            if let saved = documents[clip.id], saved.represents(clip) {
                document = saved
            } else {
                document = SearchDocument(clip)
            }
            next[clip.id] = document
            if let title = document.textTitle, !titles.insert(title).inserted { repeatedTitles.insert(title) }
        }
        documents = next
    }

    fileprivate subscript(id: UUID) -> SearchDocument? { documents[id] }
}

private struct SearchDocument {
    let storageID: UUID
    let source: String
    let normalizedSource: String
    let customName: String?
    let privacy: PrivateKind?
    let recognizedText: String?
    let textTitle: String?
    let normalized: String

    init(_ clip: Clip) {
        storageID = clip.storageID
        source = clip.source
        normalizedSource = ClipQuery.normalize(clip.source)
        customName = clip.customName
        privacy = clip.privateKind
        recognizedText = clip.isPrivate ? nil : clip.recognizedText
        textTitle = !clip.isPrivate && clip.kind == .text ? clip.listTitle : nil
        normalized = ClipQuery.normalize(clip.searchFields.joined(separator: "\0"))
    }

    func represents(_ clip: Clip) -> Bool {
        storageID == clip.storageID && privacy == clip.privateKind && source == clip.source &&
            customName == clip.customName && recognizedText == clip.recognizedText
    }
}

/// Plain terms can match different fields. Explicit filters never fall back to a fuzzy match.
struct ClipQuery {
    let raw: String
    private let phrase: String
    private(set) var terms: [String] = []
    private var apps: [String] = []
    private var types: [String] = []

    init(_ input: String) {
        raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Self.normalize(raw)
        for word in normalized.split(whereSeparator: \.isWhitespace) {
            let token = String(word)
            if token.hasPrefix("app:") {
                apps.append(String(token.dropFirst(4)))
            } else if token.hasPrefix("type:") {
                types.append(String(token.dropFirst(5)))
            } else {
                terms.append(token)
            }
        }
        phrase = apps.isEmpty && types.isEmpty ? normalized : terms.joined(separator: " ")
    }

    fileprivate static func normalize(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    func results(in clips: [Clip], board: UUID?, index: ClipSearchIndex? = nil) -> [Clip] {
        if raw.isEmpty {
            guard let board else { return clips }
            return clips.filter { $0.boards.contains(board) }
        }
        var exact: [Clip] = []
        var partial: [Clip] = []
        var fuzzy: [Clip] = []
        for clip in clips where board.map({ clip.boards.contains($0) }) ?? true {
            switch match(clip, document: index?[clip.id]) {
            case .exact: exact.append(clip)
            case .partial: partial.append(clip)
            case .fuzzy: fuzzy.append(clip)
            case .none: break
            }
        }
        return exact + partial + fuzzy
    }

    func matches(_ clip: Clip) -> Bool { match(clip, document: nil) != .none }

    var highlights: [String] { terms + apps.filter { !$0.isEmpty } }

    func snippet(in body: String, excluding title: String) -> String? {
        for term in terms where !title.localizedCaseInsensitiveContains(term) {
            let exact = body.range(of: term, options: [.caseInsensitive, .diacriticInsensitive])
            guard let match = exact ?? Self.nearbyRange(term, in: body) else { continue }
            let start = body.index(match.lowerBound, offsetBy: -12, limitedBy: body.startIndex) ?? body.startIndex
            let text = body[start...].prefix(140).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (start == body.startIndex ? "" : "…") + text
        }
        return nil
    }

    private enum Rank { case exact, partial, fuzzy, none }

    private func match(_ clip: Clip, document: SearchDocument?) -> Rank {
        if raw.isEmpty { return .exact }
        guard types.allSatisfy({ matchesType($0, clip) }) else { return .none }
        let entry = document ?? SearchDocument(clip)
        guard apps.allSatisfy({ $0.isEmpty || entry.normalizedSource.range(of: $0, options: .literal) != nil }) else { return .none }
        if terms.isEmpty || entry.normalized.range(of: phrase, options: .literal) != nil { return .exact }
        var result = Rank.partial
        for term in terms {
            if terms.count > 1, entry.normalized.range(of: term, options: .literal) != nil { continue }
            guard Self.nearbyRange(term, in: entry.normalized) != nil else { return .none }
            result = .fuzzy
        }
        return result
    }

    private func matchesType(_ type: String, _ clip: Clip) -> Bool {
        if type.isEmpty { return true }
        if type == "private" { return clip.isPrivate }
        if type == "url" { return clip.kind == .link }
        if type == "file" { return clip.kind == .files }
        if type == "otp" { return clip.privateKind == .verificationCode }
        if clip.privateKind?.rawValue.lowercased() == type { return true }
        return clip.kind.rawValue == type
    }

    static func canMatchLoosely(_ term: String) -> Bool {
        (3...48).contains(term.utf8.count) && term.utf8.allSatisfy { $0 < 128 } && term.contains(where: \.isLetter)
    }

    /// Never bridge fields or scan a whole paragraph looking for scattered initials.
    static func nearbyRange(_ needle: String, in value: String) -> Range<String.Index>? {
        guard canMatchLoosely(needle) else { return nil }
        let bytes = needle.utf8
        let text = value.utf8
        var index = bytes.startIndex
        var gap = 0
        var first = text.startIndex
        for position in text.prefix(480).indices {
            let raw = text[position]
            let byte = (65...90).contains(raw) ? raw + 32 : raw
            if byte == 0 || gap > 3 { index = bytes.startIndex; gap = 0 }
            if byte == bytes[index] {
                if index == bytes.startIndex { first = position }
                index = bytes.index(after: index)
                if index == bytes.endIndex { return first..<text.index(after: position) }
                gap = 0
            } else if index != bytes.startIndex {
                gap += 1
            }
        }
        return nil
    }
}

extension Clip {
    var searchFields: [String] {
        if let privateKind { return [customName ?? "", source, "private", privateKind.title] }
        var values = [customName ?? "", source, kind.rawValue, detail]
        if kind == .link { values.append(listTitle) }
        values.append(preview)
        if let recognizedText { values.append(recognizedText) }
        return values
    }
}
