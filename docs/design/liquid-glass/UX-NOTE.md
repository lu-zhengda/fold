# Fold Liquid Glass redesign: UX note (mockups)

Static SwiftUI renders at 2x with sample data. See "How these were rendered" at the end before judging the glass.

## Layout
- **One glass surface.** The shelf is a single panel (860 × 475 pt, 26 pt continuous corners, same radius as toggle 1.6.0). Glass appears only on that surface (`glassEffect(.regular)` inside a `GlassEffectContainer`). Everything on top of it is flat: the preview card is one solid fill (white 55 % in Light, white 7 % in Dark, 18 pt corners). Rows have no fill. The panel has no shadow, glow or rim outside its rounded corners.
- **Header (54 pt).** Board chips sit on the left: History (clock), Favorites (star), each custom pinboard (pin), then **+** for a new pinboard. Only the current board's chip gets a fill (primary 10 %). Search (a flat capsule), Pause/Resume and Settings sit on the right. Pause turns into an orange play icon while capture is paused, so the state shows without any words.
- **History list (330 pt, left).** Each 40 pt row has a 28 pt thumbnail (the real image, a color swatch, the file icon, or the kind symbol on a flat 7 % tile), the title, a star or pin when the clip is on a board, and the age. The selected row uses a solid accent fill with white text.
- **Preview card (right).** The preview body changes by kind:
  - image: scaled to fit
  - text: body text, with search matches tinted flat accent
  - code: monospaced
  - link: globe plus URL
  - files: icon, name, type and size
  - color: swatch plus hex

  The footer holds the source app icon, the title, the line "source · detail · age", Favorite, Delete and **Paste ↩** (**Copy ↩** when automatic insertion isn't allowed).
- **Empty states.** Icon plus a short title only: No Clips, No Matches, Empty (board).
- **Settings.** Same B pattern as toggle: a 200 pt sidebar of colored icon tiles, with a page on the right. The window is opaque, with flat cards and no glass.
  - **General:** Open at Login, Shortcut ⌃⌥V, Auto Paste, Version, Auto Update, Updates (Up to date · Check).
  - **Capture:** Capture on/off, History (live count and size), Unpinned Clips (count · Clear).
  - **Pinboards:** the board list with live counts, + and −, and a preview that hosts the real `FoldPanel` view scaled to 50 % and filtered to the selected board.
- **Nothing removed.** Every current feature stays. Here is where the old ••• menu items went:
  - New Pinboard: **+** chip, or **+** in Settings › Pinboards
  - Pause/Resume: header button
  - Enable Automatic Insertion: Settings › General › Auto Paste
  - Remove Pinboard: − in Settings › Pinboards, or right-click a chip
  - Clear Unpinned History: Settings › Capture (keeps its confirmation alert)
  - Settings: gear, or ⌘,
  - Hide: Esc
  - Quit: ⌘Q, and the menu bar icon's menu

  Rename Clip, Preview (Space), Pinboards and Delete stay in the row's context menu. The menu bar icon's menu is unchanged.

## Keyboard (unchanged from today unless noted)
- ⌃⌥V opens and closes the shelf. Typing goes straight into search (⌘F also focuses it). ↑/↓ move through the list, and the preview follows.
- Return pastes (or copies when Auto Paste is off). ⌘C copies and closes. Space opens the large preview. ⌘D toggles Favorite. ⌫ deletes the clip. Esc clears search first, then closes.
- New: ⌘1 to ⌘9 switch boards in chip order, and ⌘N creates a pinboard.
- Tab order: chips, then search, then Pause and Settings, then the list, then the card buttons.

## Accessibility
- Each row is one element: "title, kind, from source, age", with button and selected traits. Its actions are Paste, Copy, Preview, Favorite, Rename and Delete.
- Icon-only controls carry accessibility labels: New Pinboard, Pause Capture/Resume Capture, Settings, Add to Favorites/Remove from Favorites, Delete, Clear Search. Labelled controls get no tooltips.
- Chips expose the selected trait. Hit targets are at least 28 pt. Text uses system sizes.
- No label is ever cut inside a word or at a hyphen:
  - Hyphens display as U+2011 (non-breaking).
  - Single-line titles drop whole words and end in "…" (`WordFitText`).
  - URLs collapse to host/…/last component (`URLFitText`).
  - Body text and code wrap only at spaces.
- Labels on one line keep at least 8 pt between them (toggle's minimum is 6 pt).

## Reduce Transparency, Reduce Motion, Increase Contrast
- **Reduce Transparency:** the panel uses an opaque `windowBackgroundColor` fill instead of glass. Cards, hover and selection keep the same flat tints.
- **Reduce Motion:** the panel opens and closes with a plain fade (no scale or spring). Switching boards and moving the selection are instant, with no sliding highlight.
- **Increase Contrast:** a 1 pt primary border (55 %) is added to the panel. Selection already uses a solid accent fill, so it doesn't rely on tint alone.

## Hover and press
- One shared hover target for the whole panel (`hovered: Int?`), drawn by one `HoverPlate`: flat `Color.primary` at 0.08, or 0.12 while pressed. It has no rim, shadow or glass. Because no row keeps its own hover state, a highlight can't stick. Same constants as toggle 1.6.0 `HoverPlateMetrics`.

## How these were rendered
- The renders are real SwiftUI views (`mockup-src/`), drawn offscreen with `ImageRenderer` at 2x on macOS 27.
- **The panel glass is real.** The panel uses `glassEffect(.regular)` inside a `GlassEffectContainer`, the same path the app would ship. It's drawn with `ImageRenderer` offscreen inside a running AppKit app: an `NSApplication` with a run loop, plus one hidden hosting window created before rendering (without it, the glass renders blank). The Mac's screen stayed locked: nothing was captured from the live screen and nothing was unlocked.
  - The panel is masked to its own rounded rectangle, which drops the glass's built-in drop shadow, so nothing draws outside the corners.
  - The Pinboards preview in Settings hosts the same real-glass panel.
  - On dark glass, a semantic `Color.accentColor` fill picks up vibrancy and turns bright cyan, which made white labels unreadable. The selected row and the Paste button therefore use the system accent resolved to a fixed sRGB colour (`SolidAccent`). This is the same solid accent the design specifies, not a design change.
  - On a live screen the glass will also react to whatever is actually behind the panel. Here it refracts the sample backdrop.
- **Some controls are hand-drawn** because `ImageRenderer` can't draw AppKit-backed controls: switches, keycaps, push buttons, the search field with its caret, and the window title bar with its traffic lights.
- The backdrop is the same sample gradient used for the toggle mockups. The image clip is a drawn landscape. App and file icons are the system's own icons, flattened to sRGB.
- The Settings window is drawn as a view, not a real titled window, so it has no system window shadow.
