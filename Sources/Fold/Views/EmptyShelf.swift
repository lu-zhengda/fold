import SwiftUI

struct EmptyShelf: View {
    let symbol: String
    let title: String
    let detail: String
    var button: String?
    var action: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(GlassInk.readable)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.primary)
                .reportFrame("empty-title")
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(GlassInk.readable)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
            if let button { Button(button, action: action).padding(.top, 2) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
        .padding(16)
        .accessibilityElement(children: .contain)
    }
}
