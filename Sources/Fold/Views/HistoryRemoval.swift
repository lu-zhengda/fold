import SwiftUI

extension View {
    func confirmHistoryRemoval(scope: Binding<ClearScope?>, remove: @escaping (ClearScope) -> Void) -> some View {
        alert(item: scope) { target in
            let count = target.count == 1 ? "1 unpinned clip" : "\(target.count) unpinned clips"
            return Alert(
                title: Text("Clear \(count)?"),
                message: Text("This permanently deletes unpinned history, including private clips. Favorites and other pinned clips stay."),
                primaryButton: .destructive(Text("Clear Unpinned Clips")) { remove(target) },
                secondaryButton: .cancel()
            )
        }
    }
}

enum RetentionChange: Identifiable {
    case limit(HistoryLimit)
    case days(Int)

    var id: String {
        switch self {
        case .limit(let limit): limit.id
        case .days(let days): "\(days)d"
        }
    }

    @MainActor
    func removalCount(in store: ShelfStore, now: Date = .now) -> Int {
        switch self {
        case .limit(let limit):
            guard limit.isLower(than: store.historyLimit), let cap = limit.maxUnpinned else { return 0 }
            return max(0, store.unpinnedCount - cap)
        case .days(let days):
            guard days > 0 else { return 0 }
            let cutoff = now.addingTimeInterval(-86_400 * Double(days))
            return store.history.clips.filter { $0.boards.isEmpty && $0.date < cutoff }.count
        }
    }

    @MainActor
    func apply(to store: ShelfStore) {
        switch self {
        case .limit(let limit): store.historyLimit = limit
        case .days(let days): store.preferences.retentionDays = days
        }
    }
}
