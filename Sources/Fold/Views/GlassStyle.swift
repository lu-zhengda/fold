import AppKit
import SwiftUI

enum Metrics {
    static let panelWidth: CGFloat = 860
    static let panelHeight: CGFloat = 475
    static let cardRadius: CGFloat = 18
    static let rowRadius: CGFloat = 10
    static let labelGap: CGFloat = 8
    static let headerHeight: CGFloat = 54
    static let rowHeight: CGFloat = 40
    static let compactWidth: CGFloat = 540
    static let compactHeight: CGFloat = 440
    static let listWidth: CGFloat = 330
    static let chipSpacing: CGFloat = 6
}

enum HoverPlateMetrics {
    static let opacity = 0.08
    static let pressedOpacity = 0.12
    static let cornerRadius = Metrics.rowRadius
}

enum GlassInk {
    static let readableOpacity = 0.85
    static var readable: ReadableInk { ReadableInk() }

    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.primary : Color.primary.opacity(readableOpacity)
    }
}

struct ReadableInk: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        AnyShapeStyle(GlassInk.color(environment.colorScheme))
    }
}

enum PanelChrome {
    static let identifier = "fold-panel"
}

struct HoverPlate: View {
    var pressed: Bool
    var radius: CGFloat = HoverPlateMetrics.cornerRadius

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.primary.opacity(pressed ? HoverPlateMetrics.pressedOpacity : HoverPlateMetrics.opacity))
    }
}

enum FlatCardMetrics {
    static let darkFill = 0.07
    static let lightFill = 0.55
}

struct FlatCard: View {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = Metrics.cardRadius

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(scheme == .dark ? Color.white.opacity(FlatCardMetrics.darkFill) : Color.white.opacity(FlatCardMetrics.lightFill))
    }
}

struct AccentRGB {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
}

enum SolidAccent {
    static let control = AccentRGB(red: 0, green: 0.38, blue: 0.80)

    static var fill: Color {
        Color(.sRGB, red: Double(control.red), green: Double(control.green), blue: Double(control.blue), opacity: 1)
    }

    static var rgb: AccentRGB { control }
}

enum StatusInk {
    static let attentionLight = AccentRGB(red: 0.60, green: 0.20, blue: 0)
    static let attentionDark = AccentRGB(red: 1, green: 0.74, blue: 0.18)
    static let favoriteLight = AccentRGB(red: 0.56, green: 0.36, blue: 0)
    static let clearLight = AccentRGB(red: 0.68, green: 0.09, blue: 0.08)
    static let clearDark = AccentRGB(red: 1, green: 0.50, blue: 0.47)

    static func attention(_ scheme: ColorScheme) -> Color {
        fill(scheme == .dark ? attentionDark : attentionLight)
    }

    static func favorite(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.yellow : fill(favoriteLight)
    }

    static func clear(_ scheme: ColorScheme) -> Color {
        fill(scheme == .dark ? clearDark : clearLight)
    }

    static func fill(_ rgb: AccentRGB) -> Color {
        Color(.sRGB, red: Double(rgb.red), green: Double(rgb.green), blue: Double(rgb.blue), opacity: 1)
    }
}

struct AttentionInk: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        AnyShapeStyle(StatusInk.attention(environment.colorScheme))
    }
}

struct ClearInk: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        AnyShapeStyle(StatusInk.clear(environment.colorScheme))
    }
}

struct ClearLabeledButton: View {
    var count: Int?
    var action: () -> Void
    var interactive = true
    @State private var hovered = false
    @State private var pressed = false

    var body: some View {
        Button {
            guard interactive else { return }
            action()
        } label: {
            HStack(spacing: Metrics.chipSpacing) {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
                    .reportFrame("clear.icon")
                Text(count.map { "Clear \($0) unpinned \($0 == 1 ? "clip" : "clips")" } ?? "Clear")
                    .font(.system(size: 13, weight: .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .reportFrame("clear.label")
            }
            .foregroundStyle(ClearInk())
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background {
                if hovered || pressed {
                    Capsule()
                        .fill(Color.primary.opacity(pressed ? HoverPlateMetrics.pressedOpacity : HoverPlateMetrics.opacity))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "Clear \($0) unpinned clips" } ?? "Clear")
        .onContinuousHover { phase in
            switch phase {
            case .active:
                hovered = true
            case .ended:
                hovered = false
                pressed = false
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            pressed = true
        }.onEnded { _ in
            pressed = false
        })
        .reportFrame("clear")
    }
}

struct PanelGlass: ViewModifier {
    static let darkTint = 0.20
    static let darkScrim = 0.24
    var solid = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: PanelSurface.cornerRadius, style: .continuous)
        Group {
            if reduceTransparency || solid {
                content.background(Color(nsColor: .windowBackgroundColor), in: shape)
            } else {
                GlassEffectContainer {
                    content
                        .background {
                            if scheme == .dark {
                                shape.fill(Color.black.opacity(Self.darkScrim))
                            }
                        }
                        .glassEffect(material, in: shape)
                }
            }
        }
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
            }
        }
    }

    private var material: Glass {
        scheme == .dark ? .regular.tint(Color.black.opacity(Self.darkTint)) : .regular
    }
}

extension View {
    func panelGlass(solid: Bool = false) -> some View { modifier(PanelGlass(solid: solid)) }
}

struct FramePreference: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

@MainActor
final class FrameStore {
    var frames: [String: CGRect] = [:]

    func merge(_ next: [String: CGRect]) {
        for (key, rect) in next where rect.width > 0 || rect.height > 0 {
            frames[key] = rect
        }
    }
}

extension View {
    func reportFrame(_ name: String, space: String = "fold-canvas") -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: FramePreference.self, value: [name: geo.frame(in: .named(space))])
            }
        }
    }
}

struct PanelIdentityMarker: NSViewRepresentable {
    var identifier = PanelChrome.identifier

    func makeNSView(context: Context) -> MarkerView {
        let view = MarkerView(frame: .zero)
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ view: MarkerView, context: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
    }

    final class MarkerView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

enum ShelfLabel {
    static let nonBreakingHyphen = "\u{2011}"

    static func display(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: nonBreakingHyphen)
    }

    static func uiFont(size: CGFloat, emphasized: Bool) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: emphasized ? .semibold : .regular)
    }

    static func measure(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    static func candidates(_ text: String) -> [String] {
        let displayed = display(text)
        let words = displayed.split(separator: " ").map(String.init)
        var results = [displayed]
        guard words.count > 1 else { return results }
        var count = words.count - 1
        while count >= 1 {
            results.append(words.prefix(count).joined(separator: " ") + "…")
            count -= 1
        }
        return results
    }

    static func fitting(_ text: String, width: CGFloat, font: NSFont) -> String {
        let options = candidates(text)
        for option in options where measure(option, font: font) <= max(width, 1) {
            return option
        }
        return options.last ?? display(text)
    }

    static func fittingURL(_ url: String, width: CGFloat, font: NSFont) -> String {
        let full = display(url)
        let parts = url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").split(separator: "/").map(String.init)
        var candidates = [full]
        if parts.count > 2 {
            candidates.append(display("\(parts[0])/…/\(parts[parts.count - 1])"))
        }
        if let host = parts.first {
            candidates.append(display(host))
        }
        for candidate in candidates where measure(candidate, font: font) <= width {
            return candidate
        }
        return candidates.last ?? full
    }

    static func laidOutLines(_ text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> [String] {
        lineFragments(for: text, font: font, width: width, lineLimit: lineLimit).map { fragment in
            fragment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    static func wrapsOnlyAtSpaces(_ text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> Bool {
        let starts = lineFragments(for: text, font: font, width: width, lineLimit: lineLimit).map(\.start)
        let utf16 = text.utf16
        for start in starts.dropFirst() {
            guard start > 0, start <= utf16.count else { return false }
            let index = utf16.index(utf16.startIndex, offsetBy: start)
            let prior = utf16.index(before: index)
            if utf16[prior] != 32 { return false }
        }
        return true
    }

    private struct LineFragment {
        var start: Int
        var text: String
    }

    private static func lineFragments(for text: String, font: NSFont, width: CGFloat, lineLimit: Int) -> [LineFragment] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.hyphenationFactor = 0
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = lineLimit
        container.lineBreakMode = .byWordWrapping
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let glyphRange = layout.glyphRange(for: container)
        var fragments: [LineFragment] = []
        layout.enumerateLineFragments(forGlyphRange: glyphRange) { _, _, _, range, _ in
            let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            guard characters.length > 0 else { return }
            fragments.append(LineFragment(start: characters.location, text: (text as NSString).substring(with: characters)))
        }
        return fragments
    }
}

struct WordFitText: View {
    var text: String
    var size: CGFloat = 13
    var emphasized = false

    var body: some View {
        let options = ShelfLabel.candidates(text)
        ViewThatFits(in: .horizontal) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, candidate in
                Text(candidate)
                    .font(.system(size: size, weight: emphasized ? .semibold : .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Text(options.last ?? ShelfLabel.display(text))
                .font(.system(size: size, weight: emphasized ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .accessibilityLabel(ShelfLabel.display(text))
    }
}

struct URLFitText: View {
    var url: String
    var size: CGFloat = 14

    var body: some View {
        let full = ShelfLabel.display(url)
        let parts = url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").split(separator: "/").map(String.init)
        let shortened = parts.count > 2 ? ShelfLabel.display("\(parts[0])/…/\(parts[parts.count - 1])") : full
        let host = ShelfLabel.display(parts.first ?? url)
        ViewThatFits(in: .horizontal) {
            Text(full).font(.system(size: size)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text(shortened).font(.system(size: size)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text(host).font(.system(size: size)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(GlassInk.readable)
        .accessibilityLabel(full)
    }
}

enum HistoryStats {
    static func unpinnedCount(_ history: History) -> Int {
        history.clips.filter { $0.boards.isEmpty }.count
    }

    static func byteLabel(_ history: History) -> String {
        let bytes = history.clips.reduce(0) { $0 + $1.size }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(max(bytes, 0)))
    }
}
