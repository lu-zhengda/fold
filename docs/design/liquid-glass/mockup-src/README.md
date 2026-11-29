# Fold mockup renderer

SwiftUI views for the Fold Liquid Glass redesign plus an offscreen renderer.

    swift build -c release
    .build/release/FoldMock <out-dir>        # writes <name>-light/-dark.png, check/ renders and probe JSON
    python3 selfcheck.py <out-dir>           # pixel self-check (needs numpy and Pillow)

- `Style.swift`: HoverPlate, FlatCard, PanelGlass (real `glassEffect` in a `GlassEffectContainer`), SolidAccent, WordFitText and URLFitText, probes.
- `Panel.swift`: FoldPanel (header chips, search, list rows, preview card, empty states).
- `Settings.swift`: the B sidebar Settings, whose Pinboards page hosts the real FoldPanel.
- `main.swift`: shot list and renderer. It starts an `NSApplication` run loop, creates one hidden hosting window (`NSWindow(contentViewController: NSHostingController(...))`) so Liquid Glass has a renderer, then draws every shot with `ImageRenderer` at 2x. Without that warm-up window, `glassEffect` and everything inside it render blank. The window is never shown.
