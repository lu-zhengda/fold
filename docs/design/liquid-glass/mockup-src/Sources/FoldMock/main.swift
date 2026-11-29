import AppKit
import SwiftUI

// Usage: FoldMock <outDir>
// Writes <name>.png (deliverables) and check/<name>*.png + check/<name>.json (isolation renders and element frames).
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "out"
let margin: CGFloat = 40

struct Canvas<V: View>: View {
    var dark: Bool
    var size: CGSize
    var showContent = true
    @ViewBuilder var content: () -> V
    var body: some View {
        ZStack {
            Backdrop(dark: dark)
            if showContent { content() }   // real glassEffect (GlassMode.real, the default)
        }
        .frame(width: size.width + margin * 2, height: size.height + margin * 2)
        .coordinateSpace(name: "canvas")
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}

struct Shot {
    var name: String
    var size: CGSize
    var make: (_ variant: String) -> AnyView   // "" deliverable; "bg", "nohover", "pressed", "nocard" for checks
}

@MainActor func panelShot(_ name: String, _ base: PanelState) -> Shot {
    Shot(name: name, size: Metrics.panelSize) { v in
        var s = base
        if v == "nohover" { s.drawHover = false }
        if v == "pressed" { s.pressed = true }
        if v == "nocard" { s.drawCardFill = false }
        return AnyView(FoldPanel(s: s))
    }
}

@MainActor func settingsShot(_ page: SettingsPage) -> Shot {
    Shot(name: "settings-\(page.rawValue.lowercased())", size: SettingsWindow.size) { v in
        AnyView(SettingsWindow(page: page, drawCardFill: v != "nocard"))
    }
}

@MainActor func shots() -> [Shot] {
    [
        panelShot("panel-history", PanelState(selected: 1)),
        panelShot("panel-hover", PanelState(selected: 1, hovered: 4)),
        panelShot("panel-search", PanelState(query: "invoice", clips: Sample.search, selected: 21)),
        panelShot("panel-empty", PanelState(clips: [], selected: nil)),
        panelShot("panel-favorites", PanelState(board: "Favorites", clips: Sample.on("Favorites"), selected: 6)),
        panelShot("panel-paused", PanelState(selected: 2, paused: true)),
        settingsShot(.general),
        settingsShot(.capture),
        settingsShot(.pinboards),
    ]
}

@MainActor func render(_ view: some View, to path: String) -> CGSize? {
    let r = ImageRenderer(content: view)
    r.scale = 2
    r.colorMode = .nonLinear
    // Some content (app icons) makes ImageRenderer pick an HDR colour space; flatten to plain sRGB.
    guard let src = r.cgImage,
          let ctx = CGContext(data: nil, width: src.width, height: src.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { print("FAIL \(path)"); return nil }
    ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
    guard let cg = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { print("FAIL \(path)"); return nil }
    try? data.write(to: URL(fileURLWithPath: path))
    return CGSize(width: cg.width, height: cg.height)
}

// Liquid Glass only renders through ImageRenderer inside a running AppKit app that has created a
// SwiftUI hosting window (tested: without one, glassEffect and everything inside it draw nothing).
// So: start the run loop, create one hosting window (never shown), wait, render, exit.
final class Delegate: NSObject, NSApplicationDelegate {
    var warmUp: NSWindow?
    @MainActor func applicationDidFinishLaunching(_ n: Notification) {
        let w = NSWindow(contentViewController: NSHostingController(rootView: Color.clear.frame(width: 20, height: 20)))
        _ = w.contentView
        warmUp = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            MainActor.assumeIsolated { renderAll() }
            exit(0)
        }
    }
}

@MainActor func renderAll() {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: outDir + "/check", withIntermediateDirectories: true)
    // Calibration: what Color.primary resolves to (opaque base white in light, black in dark).
    for dark in [false, true] {
        _ = render(ZStack { (dark ? Color.black : Color.white); Color.primary }.frame(width: 20, height: 20)
                    .environment(\.colorScheme, dark ? .dark : .light),
                   to: "\(outDir)/check/primary-\(dark ? "dark" : "light").png")
    }
    // Calibration 3: the solid accent off glass, to check the selected row and Paste keep it on glass.
    for dark in [false, true] {
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            _ = render(SolidAccent.fill.frame(width: 20, height: 20).environment(\.colorScheme, dark ? .dark : .light),
                       to: "\(outDir)/check/accent-\(dark ? "dark" : "light").png")
        }
    }
    // Calibration 2: Color.primary drawn on the panel glass (the hover plate's real context).
    for dark in [false, true] {
        for withSwatch in [true, false] {
            let v = ZStack {
                Backdrop(dark: dark)
                ZStack { if withSwatch { Color.primary.frame(width: 60, height: 60) } }
                    .frame(width: 200, height: 120)
                    .panelGlass()
                    .mask(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
            }
            .frame(width: 280, height: 200)
            .environment(\.colorScheme, dark ? .dark : .light)
            _ = render(v, to: "\(outDir)/check/primary-glass-\(dark ? "dark" : "light")\(withSwatch ? "" : "-base").png")
        }
    }
    for shot in shots() {
        for dark in [false, true] {
            let mode = dark ? "dark" : "light"
            let name = "\(shot.name)-\(mode)"
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                Probe.shared.frames = [:]
                let px = render(Canvas(dark: dark, size: shot.size) { shot.make("") }, to: "\(outDir)/\(name).png")
                let frames = Probe.shared.frames.mapValues { [$0.minX, $0.minY, $0.width, $0.height] }
                if let json = try? JSONSerialization.data(withJSONObject: ["frames": frames, "px": [px?.width ?? 0, px?.height ?? 0]], options: [.sortedKeys, .prettyPrinted]) {
                    try? json.write(to: URL(fileURLWithPath: "\(outDir)/check/\(name).json"))
                }
                _ = render(Canvas(dark: dark, size: shot.size, showContent: false) { EmptyView() }, to: "\(outDir)/check/\(name)-bg.png")
                for v in (shot.name == "panel-hover" ? ["nohover", "pressed", "nocard"] : ["nocard"]) {
                    _ = render(Canvas(dark: dark, size: shot.size) { shot.make(v) }, to: "\(outDir)/check/\(name)-\(v).png")
                }
                print("ok \(name) \(Int(px?.width ?? 0))x\(Int(px?.height ?? 0))")
            }
        }
    }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
