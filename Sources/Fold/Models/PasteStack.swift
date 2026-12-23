import Foundation

enum PasteStackOrder: String, Codable, CaseIterable {
    case fifo
    case lifo

    var title: String {
        switch self {
        case .fifo: "FIFO"
        case .lifo: "LIFO"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .fifo: "First In, First Out"
        case .lifo: "Last In, First Out"
        }
    }

    var symbol: String {
        switch self {
        case .fifo: "arrow.down"
        case .lifo: "arrow.up"
        }
    }

    var toggled: Self {
        self == .fifo ? .lifo : .fifo
    }
}

struct PasteStackEntry: Identifiable, Equatable {
    let id: UUID
    let clipID: UUID

    init(id: UUID = UUID(), clipID: UUID) {
        self.id = id
        self.clipID = clipID
    }
}

/// Ordered sequential paste queue storing only clip references, never raw payloads.
struct PasteStack: Equatable {
    static let maxEntries = 50

    var isRecording = false
    var order = PasteStackOrder.fifo
    var entries: [PasteStackEntry] = []

    var isActive: Bool { isRecording || !entries.isEmpty }
    var count: Int { entries.count }

    /// Entries ordered from next-to-paste (index 0) to last.
    var orderedEntries: [PasteStackEntry] {
        order == .fifo ? entries : Array(entries.reversed())
    }

    var nextEntry: PasteStackEntry? {
        order == .fifo ? entries.first : entries.last
    }

    /// Returns the 1-based position of a clip's earliest upcoming slot in paste order.
    func nextPosition(of clipID: UUID) -> Int? {
        guard let index = orderedEntries.firstIndex(where: { $0.clipID == clipID }) else { return nil }
        return index + 1
    }

    @discardableResult
    mutating func enqueue(_ clipID: UUID) -> PasteStackEntry {
        if entries.count >= Self.maxEntries {
            entries.removeFirst()
        }
        let entry = PasteStackEntry(clipID: clipID)
        entries.append(entry)
        return entry
    }

    @discardableResult
    mutating func remove(entryID: UUID) -> PasteStackEntry? {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return nil }
        return entries.remove(at: index)
    }

    /// Removes a pasted entry and stops auto-recording so mid-sequence copies or cuts do not hijack remaining entries.
    @discardableResult
    mutating func consume(entryID: UUID) -> PasteStackEntry? {
        guard let removed = remove(entryID: entryID) else { return nil }
        isRecording = false
        return removed
    }

    @discardableResult
    mutating func popNext() -> PasteStackEntry? {
        guard let next = nextEntry else { return nil }
        return consume(entryID: next.id)
    }

    mutating func move(entryID: UUID, by delta: Int) {
        guard delta != 0 else { return }
        var ordered = orderedEntries
        guard let index = ordered.firstIndex(where: { $0.id == entryID }) else { return }
        let target = index + delta
        guard ordered.indices.contains(target) else { return }
        ordered.swapAt(index, target)
        entries = order == .fifo ? ordered : Array(ordered.reversed())
    }

    mutating func toggleOrder() {
        order = order.toggled
    }

    mutating func prune(validClipIDs: Set<UUID>) {
        guard !entries.isEmpty else { return }
        entries.removeAll { !validClipIDs.contains($0.clipID) }
        if entries.isEmpty { isRecording = false }
    }

    mutating func clear() {
        entries.removeAll()
        isRecording = false
    }
}
