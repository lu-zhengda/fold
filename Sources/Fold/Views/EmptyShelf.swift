import SwiftUI

struct EmptyShelf: View {
    let searching: Bool
    let board: Bool
    let paused: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(GlassInk.readable)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.primary)
                .reportFrame("empty-title")
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if searching { return "magnifyingglass" }
        if board { return "pin" }
        if paused { return "pause.circle" }
        return "clipboard"
    }

    private var title: String {
        if searching { return "No Matches" }
        if board { return "Empty" }
        if paused { return "Paused" }
        return "No Clips"
    }
}
