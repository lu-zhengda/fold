import AppKit
import SwiftUI

// MARK: - Probes (element frames for the self-check; no effect on pixels)

@MainActor final class Probe {
    static let shared = Probe()
    var frames: [String: CGRect] = [:]
}

private struct ProbeOnKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// Off inside the Settings panel preview so its scaled copy doesn't overwrite the real frames.
    var probeOn: Bool {
        get { self[ProbeOnKey.self] }
        set { self[ProbeOnKey.self] = newValue }
    }
}

struct ProbeModifier: ViewModifier {
    @Environment(\.probeOn) private var on
    var name: String
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            let _ = MainActor.assumeIsolated { if on { Probe.shared.frames[name] = g.frame(in: .named("canvas")) } }
            Color.clear
        })
    }
}

extension View {
    func probe(_ name: String) -> some View { modifier(ProbeModifier(name: name)) }
}

// MARK: - Metrics shared with toggle 1.6.0

enum Metrics {
    static let panelSize = CGSize(width: 860, height: 475)
    static let panelRadius: CGFloat = 26          // toggle PanelSurface.cornerRadius
    static let cardRadius: CGFloat = 18
    static let rowRadius: CGFloat = 10
    static let labelGap: CGFloat = 8              // toggle minimum label gap is 6 pt
}

enum HoverPlateMetrics {                          // same values as toggle 1.6.0
    static let opacity = 0.08
    static let pressedOpacity = 0.12
}

/// The one hover/press treatment: a flat Color.primary tint, no rim, no shadow, no glass.
struct HoverPlate: View {
    var pressed: Bool
    var radius: CGFloat = Metrics.rowRadius
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.primary.opacity(pressed ? HoverPlateMetrics.pressedOpacity : HoverPlateMetrics.opacity))
    }
}

/// Flat card fill: one solid colour, no material, no stroke, no shadow.
struct FlatCard: View {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = Metrics.cardRadius
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(scheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.55))
    }
}

/// How the panel glass is drawn. `.real` (the default, used for every mockup) is the shipping path:
/// `glassEffect` inside a `GlassEffectContainer`. ImageRenderer draws it offscreen as long as the renderer
/// runs inside a live NSApplication that has created a hosting window (see main.swift). `.simulated` is a
/// fallback for renderers without that setup; no mockup uses it.
enum GlassMode { case real, simulated(backdrop: AnyView) }

private struct GlassModeKey: EnvironmentKey { static let defaultValue: GlassMode = .real }
extension EnvironmentValues {
    var glassMode: GlassMode {
        get { self[GlassModeKey.self] }
        set { self[GlassModeKey.self] = newValue }
    }
}

/// The only glass in Fold: the panel surface. Reduce Transparency swaps it for an opaque fill.
struct PanelGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.glassMode) private var mode
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous)
        Group {
            if reduceTransparency {
                content.background(Color(nsColor: .windowBackgroundColor), in: shape)
            } else {
                switch mode {
                case .real:
                    GlassEffectContainer { content.glassEffect(.regular, in: shape) }
                case .simulated(let backdrop):
                    content.background {
                        ZStack {
                            backdrop
                            (scheme == .dark ? Color.black.opacity(0.42) : Color.white.opacity(0.60))
                        }
                        .clipShape(shape)
                        .overlay {
                            shape.strokeBorder(LinearGradient(
                                colors: [.white.opacity(scheme == .dark ? 0.28 : 0.85), .white.opacity(0.05), .white.opacity(scheme == .dark ? 0.16 : 0.5)],
                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                        }
                    }
                }
            }
        }
        .overlay { if contrast == .increased { shape.strokeBorder(Color.primary.opacity(0.55), lineWidth: 1) } }
    }
}

extension View {
    func panelGlass() -> some View { modifier(PanelGlass()) }
}

// MARK: - Sample wallpaper-like backdrop (same as the toggle mockups)

struct Backdrop: View {
    var dark: Bool
    var body: some View {
        LinearGradient(
            colors: dark
                ? [Color(red: 0.30, green: 0.15, blue: 0.42), Color(red: 0.15, green: 0.20, blue: 0.48),
                   Color(red: 0.10, green: 0.32, blue: 0.42), Color(red: 0.42, green: 0.26, blue: 0.20)]
                : [Color(red: 0.96, green: 0.62, blue: 0.78), Color(red: 0.66, green: 0.72, blue: 0.96),
                   Color(red: 0.56, green: 0.86, blue: 0.86), Color(red: 0.98, green: 0.86, blue: 0.55)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Hand-drawn controls (ImageRenderer cannot draw AppKit-backed controls)

struct MockSwitch: View {
    var on: Bool
    var body: some View {
        Capsule()
            .fill(on ? Color.accentColor : Color.primary.opacity(0.16))
            .frame(width: 38, height: 22)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 18, height: 18).padding(2)
            }
    }
}

struct Keycaps: View {
    var keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { k in
                Text(k).font(.system(size: 12, weight: .medium))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
        }
    }
}

struct PushButton: View {
    var title: String
    var role: ButtonRole?
    var body: some View {
        Text(title).font(.system(size: 13))
            .foregroundStyle(role == .destructive ? Color.red : Color.primary)
            .padding(.horizontal, 12).frame(height: 24)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

/// System icons are drawn into a plain 8-bit sRGB bitmap first; drawing the NSImage directly makes
/// ImageRenderer switch the whole render to an HDR colour space.
@MainActor func sRGBIcon(_ image: NSImage, px: Int = 96) -> Image {
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return Image(nsImage: image) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = ctx.makeImage() else { return Image(nsImage: image) }
    return Image(decorative: cg, scale: 2)
}

struct AppIcon: View {
    var bundle: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            sRGBIcon(NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
        } else {
            Image(systemName: "app").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

struct FileIcon: View {
    var type: String
    var body: some View {
        let icon: NSImage = type == "folder"
            ? NSWorkspace.shared.icon(for: .folder)
            : NSWorkspace.shared.icon(for: .init(filenameExtension: type) ?? .data)
        sRGBIcon(icon).resizable().interpolation(.high)
    }
}

/// Stand-in for a copied screenshot: a drawn landscape, no real user content. Scales with its frame.
struct PhotoArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.48), Color(red: 0.55, green: 0.62, blue: 0.92)],
                               startPoint: .bottom, endPoint: .top)
                Circle().fill(Color(red: 1, green: 0.93, blue: 0.75)).frame(width: w * 0.13)
                    .position(x: w * 0.65, y: h * 0.48)
                Mountains(peaks: [0.0, 0.55, 0.25, 0.75, 0.35, 0.6, 0.15]).fill(Color(red: 0.36, green: 0.34, blue: 0.56))
                    .frame(height: h * 0.45)
                Mountains(peaks: [0.2, 0.4, 0.1, 0.5, 0.2, 0.35, 0.05]).fill(Color(red: 0.20, green: 0.22, blue: 0.38))
                    .frame(height: h * 0.28)
            }
            .frame(width: w, height: h)
        }
        .aspectRatio(16 / 10, contentMode: .fit)
    }
}

struct Mountains: Shape {
    var peaks: [CGFloat]
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        for (i, h) in peaks.enumerated() {
            p.addLine(to: CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(peaks.count - 1), y: r.minY + r.height * (1 - h) * 0.9))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Text that never breaks inside a word or at a hyphen

extension String {
    /// Display-only: hyphens become non-breaking (U+2011) so lines can't break at them.
    var noBreakHyphens: String { replacingOccurrences(of: "-", with: "\u{2011}") }
}

/// One line that is never cut inside a word: whole trailing words drop and "…" is added until it fits.
/// (A single word longer than the space is the only case that still tail-truncates.)
struct WordFitText: View {
    var text: String
    var body: some View {
        let words = text.noBreakHyphens.split(separator: " ").map(String.init)
        ViewThatFits(in: .horizontal) {
            ForEach(0..<max(words.count, 1), id: \.self) { i in
                Text(i == 0 ? text.noBreakHyphens : words.prefix(words.count - i).joined(separator: " ") + "…")
                    .lineLimit(1).fixedSize()
            }
            Text(text.noBreakHyphens).lineLimit(1).truncationMode(.tail)
        }
    }
}

/// A URL on one line: full if it fits, else host/…/last path component. Never wraps.
struct URLFitText: View {
    var url: String
    var body: some View {
        let parts = url.replacingOccurrences(of: "https://", with: "").split(separator: "/").map(String.init)
        ViewThatFits(in: .horizontal) {
            Text(url.noBreakHyphens).lineLimit(1).fixedSize()
            if parts.count > 2 {
                Text("\(parts[0])/…/\(parts[parts.count - 1])".noBreakHyphens).lineLimit(1).fixedSize()
            }
            Text(parts.first ?? url).lineLimit(1).fixedSize()
        }
    }
}

// MARK: - Accent fill that stays solid on glass

/// On dark glass, semantic colours (accentColor, primary) render vibrant: a solid accent row
/// measured (80, 223, 255) instead of the system blue, leaving white text unreadable. Solid
/// accent fills therefore use the system accent resolved to a concrete sRGB colour for the
/// current appearance, which the glass composites normally.
enum SolidAccent {
    @MainActor static var fill: Color {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return Color(.sRGB, red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }
}
