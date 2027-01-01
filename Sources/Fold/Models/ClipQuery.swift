import Foundation

/// Rebuild only changed documents. The cache uses the same redacted fields as a one-off search.
struct ClipSearchIndex {
    private var documents: [UUID: SearchDocument] = [:]
    private(set) var repeatedTitles: Set<String> = []

    mutating func update(_ clips: [Clip], publicOnly: Bool = false) {
        var next = [UUID: SearchDocument](minimumCapacity: clips.count)
        var titles = Set<String>()
        repeatedTitles.removeAll(keepingCapacity: true)
        for clip in clips where !publicOnly || !clip.isPrivate {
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
    private var terms: [String] = []
    private let looseTerms: [LooseTerm?]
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
        looseTerms = terms.map(LooseTerm.init)
        phrase = apps.isEmpty && types.isEmpty ? normalized : terms.joined(separator: " ")
    }

    fileprivate static func normalize(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    var semanticText: String? {
        guard types.allSatisfy({ ["", "text", "image", "link", "url"].contains($0) }),
              !terms.isEmpty, (3...256).contains(phrase.utf8.count), phrase.contains(where: \.isLetter) else { return nil }
        return phrase
    }

    func results(in clips: [Clip], board: UUID?, index: ClipSearchIndex? = nil, scores: [UUID: Double]? = nil) -> [Clip] {
        if raw.isEmpty {
            guard let board else { return clips }
            return clips.filter { $0.boards.contains(board) }
        }
        var exact: [Clip] = []
        var partial: [Clip] = []
        var fuzzy: [Clip] = []
        var related: [(Clip, Double)] = []
        for clip in clips where board.map({ clip.boards.contains($0) }) ?? true {
            if scores != nil && clip.isPrivate { continue }
            let document = index?[clip.id]
            switch match(clip, document: document) {
            case .exact: exact.append(clip)
            case .partial: partial.append(clip)
            case .fuzzy: fuzzy.append(clip)
            case .none:
                if let score = scores?[clip.id], passesFilters(clip, document: document) {
                    related.append((clip, score))
                }
            }
        }
        let extra = related.sorted { $0.1 > $1.1 }.prefix(5).map { $0.0 }
        return exact + partial + fuzzy + extra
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

    private func passesFilters(_ clip: Clip, document: SearchDocument?) -> Bool {
        guard types.allSatisfy({ matchesType($0, clip) }) else { return false }
        return apps.allSatisfy { app in
            app.isEmpty || (document?.normalizedSource ?? Self.normalize(clip.source)).range(of: app, options: .literal) != nil
        }
    }

    private func match(_ clip: Clip, document: SearchDocument?) -> Rank {
        if raw.isEmpty { return .exact }
        guard passesFilters(clip, document: document) else { return .none }
        let entry = document ?? SearchDocument(clip)
        if terms.isEmpty || entry.normalized.range(of: phrase, options: .literal) != nil { return .exact }
        var result = Rank.partial
        for (index, term) in terms.enumerated() {
            if terms.count > 1, entry.normalized.range(of: term, options: .literal) != nil { continue }
            guard looseTerms[index]?.range(in: entry.normalized) != nil else { return .none }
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

    static func nearbyRange(_ needle: String, in value: String) -> Range<String.Index>? {
        LooseTerm(needle)?.range(in: value)
    }

    /// Keep the latest viable end for each prefix. Advancing longest prefixes first
    /// prevents a repeated letter from matching the same byte twice.
    private struct LooseTerm {
        let positions: [UInt8: [Int]]
        let length: Int

        init?(_ term: String) {
            guard (3...48).contains(term.utf8.count), term.utf8.allSatisfy({ $0 < 128 }),
                  term.contains(where: \.isLetter) else { return nil }
            let bytes = Array(term.utf8)
            length = bytes.count
            positions = Dictionary(grouping: bytes.indices.reversed(), by: { bytes[$0] })
        }

        func range(in value: String) -> Range<String.Index>? {
            let text = value.utf8
            var prefixes = Array(repeating: (start: text.startIndex, end: -5), count: length)
            var fieldStart = 0
            for (offset, position) in text.prefix(480).indices.enumerated() {
                let raw = text[position]
                if raw == 0 { fieldStart = offset + 1; continue }
                let byte = (65...90).contains(raw) ? raw + 32 : raw
                guard let matches = positions[byte] else { continue }
                for index in matches {
                    if index == 0 {
                        prefixes[0] = (position, offset)
                    } else {
                        let prior = prefixes[index - 1]
                        guard prior.end >= fieldStart, offset - prior.end <= 4 else { continue }
                        if index == length - 1 { return prior.start..<text.index(after: position) }
                        prefixes[index] = (prior.start, offset)
                    }
                }
            }
            return nil
        }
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
