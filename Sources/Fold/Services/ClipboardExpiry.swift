import AppKit

/// Only the revision explicitly written by a private restore belongs to this timer.
@MainActor
final class ClipboardExpiry {
    private let board: NSPasteboard
    private(set) var sourceID: UUID?
    private var revision: Int?
    private var timer: Task<Void, Never>?

    init(board: NSPasteboard) { self.board = board }

    func arm(sourceID: UUID, revision: Int, seconds: Int) {
        cancel()
        self.sourceID = sourceID
        self.revision = revision
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, min(seconds, 600))))
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        sourceID = nil
        revision = nil
    }

    func clear() {
        defer { cancel() }
        guard let revision, board.changeCount == revision else { return }
        board.clearContents()
    }
}
