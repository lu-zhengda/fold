import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", capture = "Capture", pinboards = "Pinboards"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .general: "gearshape"; case .capture: "doc.on.clipboard"; case .pinboards: "pin" }
    }
    var color: Color {
        switch self { case .general: .gray; case .capture: .blue; case .pinboards: .orange }
    }
}

/// toggle's B pattern: icon-tile sidebar plus pages. Opaque window; no glass in Settings except the hosted panel.
struct SettingsWindow: View {
    @Environment(\.colorScheme) private var scheme
    var page: SettingsPage
    var drawCardFill = true
    static let size = CGSize(width: 960, height: 580)

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(scheme == .dark ? Color(white: 0.17) : Color(white: 0.93))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .probe("window")
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                Circle().fill($0).frame(width: 12, height: 12)
            }
            Spacer()
        }
        .padding(.horizontal, 16).frame(height: 40)
        .overlay { Text(page.rawValue).font(.system(size: 13, weight: .semibold)).probe("label:wintitle") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsPage.allCases) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(item.color))
                    Text(item.rawValue).font(.system(size: 13, weight: page == item ? .semibold : .regular))
                        .probe("label:side:\(item.rawValue)")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 36)
                .background { if page == item { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.10)) } }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.top, 8)
        .frame(width: 200).frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.04))
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .general:
            VStack(alignment: .leading, spacing: 16) {
                card {
                    Row(symbol: "power", title: "Open at Login") { MockSwitch(on: true) }
                    Hairline()
                    Row(symbol: "keyboard", title: "Shortcut") { Keycaps(keys: ["⌃", "⌥", "V"]) }
                    Hairline()
                    Row(symbol: "arrow.down.doc", title: "Auto Paste") {
                        MockSwitch(on: true)
                    }
                }
                card {
                    Row(symbol: "info.circle", title: "Version") { Value("2.0.0") }
                    Hairline()
                    Row(symbol: "arrow.triangle.2.circlepath", title: "Auto Update") { MockSwitch(on: true) }
                    Hairline()
                    Row(symbol: "checkmark.seal", title: "Updates") {
                        HStack(spacing: Metrics.labelGap) { Value("Up to date"); PushButton(title: "Check") }
                    }
                }
            }
            .padding(24).frame(maxWidth: 560, alignment: .leading)
        case .capture:
            VStack(alignment: .leading, spacing: 16) {
                card {
                    Row(symbol: "doc.on.clipboard", title: "Capture") { MockSwitch(on: true) }
                    Hairline()
                    Row(symbol: "clock", title: "History") { Value("312 clips · 48 MB") }
                    Hairline()
                    Row(symbol: "trash", title: "Unpinned Clips") {
                        HStack(spacing: Metrics.labelGap) { Value("296"); PushButton(title: "Clear", role: .destructive) }
                    }
                }
            }
            .padding(24).frame(maxWidth: 560, alignment: .leading)
        case .pinboards:
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    card {
                        ForEach(Array(Sample.boards.dropFirst().enumerated()), id: \.offset) { i, b in
                            if i > 0 { Hairline() }
                            Row(symbol: b == "Favorites" ? "star" : "pin", title: b) { Value("\(Sample.on(b).count)") }
                                .background { if b == "Favorites" { Rectangle().fill(Color.primary.opacity(0.06)) } }
                        }
                    }
                    HStack(spacing: 4) {
                        CardIcon(symbol: "plus").accessibilityLabel("New Pinboard")
                        CardIcon(symbol: "minus").accessibilityLabel("Remove Pinboard")
                    }
                }
                .frame(width: 260)
                // The preview hosts the real panel view (FoldPanel), scaled; it is not a picture of it.
                FoldPanel(s: PanelState(board: "Favorites", clips: Sample.on("Favorites"), selected: 6))
                    .environment(\.probeOn, false)
                    .scaleEffect(0.5, anchor: .topLeading)
                    .frame(width: Metrics.panelSize.width * 0.5, height: Metrics.panelSize.height * 0.5, alignment: .topLeading)
                    .accessibilityLabel("Panel preview")
                    .probe("preview")
            }
            .padding(24)
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0) { c() }
            .background { if drawCardFill { FlatCard(radius: 14) } }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .probe("scard:\(page.rawValue)")
    }
}

struct Row<Trailing: View>: View {
    var symbol: String
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
            Text(title).font(.system(size: 13)).lineLimit(1).fixedSize().probe("label:row:\(title)")
            Spacer(minLength: Metrics.labelGap)
            trailing()
        }
        .padding(.horizontal, 14).frame(minHeight: 44)
    }
}

struct Value: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).fixedSize().probe("label:value:\(text)")
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.leading, 44) }
}
