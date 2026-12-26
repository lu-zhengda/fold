import Foundation

enum HistoryLimit: String, CaseIterable, Identifiable, Equatable {
    case unlimited
    case hundred
    case fiveHundred
    case thousand
    case fiveThousand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unlimited: "Unlimited"
        case .hundred: "100"
        case .fiveHundred: "500"
        case .thousand: "1,000"
        case .fiveThousand: "5,000"
        }
    }

    var maxUnpinned: Int? {
        switch self {
        case .unlimited: nil
        case .hundred: 100
        case .fiveHundred: 500
        case .thousand: 1_000
        case .fiveThousand: 5_000
        }
    }

    private static let key = "historyLimit"

    func isLower(than previous: HistoryLimit) -> Bool {
        (maxUnpinned ?? .max) < (previous.maxUnpinned ?? .max)
    }

    static func from(persistedCap: Int?) -> HistoryLimit {
        guard let persistedCap else { return .unlimited }
        return allCases.first { $0.maxUnpinned == persistedCap } ?? .unlimited
    }

    static var stored: HistoryLimit {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key),
                  let limit = HistoryLimit(rawValue: raw) else { return .unlimited }
            return limit
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}

/// Copies made or pinned while the confirmation is open must survive.
struct ClearScope: Identifiable {
    let id = UUID()
    private let dates: [UUID: Date]
    var count: Int { dates.count }

    init(_ history: History) {
        dates = history.clips.reduce(into: [:]) { result, clip in
            if clip.boards.isEmpty { result[clip.id] = clip.date }
        }
    }

    func includes(_ clip: Clip) -> Bool { clip.boards.isEmpty && dates[clip.id] == clip.date }
}
