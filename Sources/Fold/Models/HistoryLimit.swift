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

    var persistedCap: Int? { maxUnpinned }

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
