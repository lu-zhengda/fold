import Accelerate
import Foundation
import NaturalLanguage

/// One worker per opt-in session. No asset requests or payload reads.
actor SentenceEncoder {
    private lazy var model = NLEmbedding.sentenceEmbedding(for: .english)
    var available: Bool { model != nil }

    func vector(_ text: String) -> [Double]? {
        guard !Task.isCancelled, let values = model?.vector(for: text) else { return nil }
        let length = sqrt(vDSP.dot(values, values))
        guard length > 0, length.isFinite else { return nil }
        return vDSP.divide(values, length)
    }

    func topics() -> [String: [Double]] {
        let topics = [
            "Travel": "travel flights hotel train tickets vacation",
            "Food": "food cooking recipe dinner restaurant ingredients",
            "Work": "work meeting team project agenda deadline",
            "Software": "software programming source code build compiler debugging",
            "Shopping": "shopping order delivery purchase store shipping",
            "Finance": "finance banking payment invoice budget taxes",
            "Health": "health doctor medicine hospital clinic appointment",
            "Sports": "sports exercise running training fitness gym"
        ]
        return topics.compactMapValues { vector($0) }
    }
}

struct SemanticIndex {
    struct Entry {
        let storageID: UUID
        let text: String
        let vector: [Double]?
        let topic: String?
    }

    private(set) var entries: [UUID: Entry] = [:]
    var topics: [String: [Double]] = [:]

    static func input(_ clip: Clip, ocr: Bool) -> String? {
        guard !clip.isPrivate else { return nil }
        let text: String
        switch clip.kind {
        case .text, .link: text = clip.preview
        case .image where ocr: text = clip.recognizedText ?? ""
        default: return nil
        }
        var bytes = text.utf8.prefix(512)
        while !bytes.isEmpty {
            if let sample = String(validating: bytes, as: UTF8.self) {
                return sample.allSatisfy(\.isWhitespace) ? nil : sample
            }
            bytes = bytes.dropLast()
        }
        return nil
    }

    /// Drop stale entries synchronously, including changes to protection or OCR on the same payload.
    mutating func reconcile(_ clips: [Clip], ocr: Bool) -> [Int] {
        var keep = Set<UUID>()
        var pending: [Int] = []
        for index in clips.indices.prefix(500) {
            let clip = clips[index]
            guard let text = Self.input(clip, ocr: ocr) else { continue }
            if let saved = entries[clip.id], saved.storageID == clip.storageID, saved.text == text {
                keep.insert(clip.id)
            } else {
                pending.append(index)
            }
        }
        entries = entries.filter { keep.contains($0.key) }
        return pending
    }

    func label(_ vector: [Double]) -> String? {
        guard !vector.isEmpty else { return nil }
        let scores = topics.compactMapValues { $0.count == vector.count ? vDSP.dot(vector, $0) : nil }
        let best = scores.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
        }
        guard let best, best.value >= 0.55 else { return nil }
        return best.key
    }

    mutating func insert(_ clip: Clip, ocr: Bool, vector: [Double]?) {
        guard let text = Self.input(clip, ocr: ocr) else { return }
        entries[clip.id] = Entry(storageID: clip.storageID, text: text, vector: vector, topic: vector.flatMap(label))
    }

    func scores(for vector: [Double]) -> [UUID: Double] {
        entries.compactMapValues { entry in
            guard !vector.isEmpty, let saved = entry.vector, saved.count == vector.count else { return nil }
            let score = vDSP.dot(saved, vector)
            return score >= 0.50 ? score : nil
        }
    }
}
