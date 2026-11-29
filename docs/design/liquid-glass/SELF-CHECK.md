# Fold mockups: self-check

Every image was checked against bro's rules before reporting. Pixel checks are automated (`mockup-src/selfcheck.py`) and compare each deliverable with check-only renders of the *same* scene that differ in one thing only: backdrop alone (`-bg`), card fill off (`-nocard`), hover off (`-nohover`), pressed (`-pressed`). Element frames come from geometry probes written at render time. The panel glass in every image is real `glassEffect`. Result: **142 of 142 pixel checks pass, and every source/manual check passes. No failures were reclassified.**

Fixed during the check (each failed first):
- **Earlier round:** code preview overflowing the card and panel (caught by the outside-corners check); HDR colour space from system icons (renders were PQ-tagged, so icons are now flattened to sRGB); list overflow above the header; code clipped mid-token (code now wraps only at spaces).
- **Real-glass round:**
  - The first real-glass render was blank inside the panel, but the checks still passed vacuously. A new **Surface rendered (not blank)** check now guards against that. The cause was a missing hosting window, and the renderer now creates one before drawing.
  - With real glass, the dark pressed hover measured 0.107 against an expected 0.102, because `Color.primary` is vibrant on dark glass. The calibration was fixed by measuring `Color.primary` *on the glass* rather than off it. The rendered value itself did not change.
  - Visual review found the dark selected row and Paste button rendering bright cyan (80,223,255), with unreadable white text: `Color.accentColor` picks up vibrancy on dark glass. These fills now use the system accent resolved to fixed sRGB (`SolidAccent`), and a new **Accent fills stay solid on glass** check enforces it.

`Color.primary` calibration (measured from calibration renders): off glass, alpha 0.847 in Light and 0.847 in Dark; on the panel glass, 0.847 in Light and 0.899 in Dark (glass vibrancy). The hover plate sits on glass, so the 0.08/0.12 spec is checked as an effective 0.068/0.102 overlay in Light and 0.072/0.108 in Dark. The code is the same expression toggle 1.6.0 ships (`Color.primary.opacity(0.08)`).

## Source and manual checks (all images)

| Rule | Result | How checked |
|---|---|---|
| Only the panel/window is glass | PASS | `rg "glassEffect\("` in mockup-src gives exactly one call: the panel surface in `PanelGlass`, a real `glassEffect(.regular)` inside a `GlassEffectContainer`. Rows, chips, search, buttons, cards and the Settings window use flat `Color` fills only. The panel is masked to its own rounded rectangle. In the Pinboards preview, the hosted panel (also real glass) sits on the opaque window, so there is no glass behind glass. Pixel side: the card checks below, plus the "Surface rendered" check, which proves the glass actually drew. |
| Hover is one shared target that can't stick | PASS | The only hover state is `PanelState.hovered: Int?`, and rows take `hovered == id` from it; no row has its own `@State`. Pixel side: the hover vs no-hover diff is zero outside the hovered row. |
| No subtitles, taglines or helper text | PASS | Every literal string rendered (`rg 'Text\("…"\)', title:, Value(…)`) was reviewed. **Control titles:** History, Favorites, Work, Snippets, Search, Paste, Copy, Check, Clear, General, Capture, Pinboards, Open at Login, Shortcut, Auto Paste, Version, Auto Update, Updates, History, Unpinned Clips. **Live values:** 2.0.0, Up to date, 312 clips · 48 MB, 296, board counts, ages. **Content:** clip titles, source · detail · age, preview bodies. **Empty titles:** No Clips, No Matches, Empty. Today's helper lines are gone: "Copy text, images, or files to see them here.", "Try a different search.", "↑ ↓ Navigate", "Leave the name blank…". |
| No tooltips on labelled controls | PASS | `rg "\.help\("` in mockup-src returns 0. Icon-only controls carry accessibility labels instead. |
| Labels never break mid-word or at a hyphen | PASS | Hyphens render as U+2011. `WordFitText` drops whole words and adds "…". `URLFitText` collapses to host/…/last. Body text and code wrap only at spaces. Pixel side: every probed label is one line. I also looked at all 18 images: every "…" follows a whole word ("Dinner moved to 7:30, same…", "let panel =…", "let panel = NSPanel(contentRect:…"), and Q4-report.pdf, Invoice-2026-11.pdf and INV-4821-B are unbroken. |
| Labels never touch | PASS | Pixel side: the gap check above (minimum spacing is 8 pt in code). |
| No background behind section titles | PASS | Fold has no section titles. Unselected chips, the empty-state title and the window title have no fill (the title check above). The only filled label is the selected chip, which shows selection and isn't a title. |
| No shadow outside rounded corners | PASS | Pixel side: the outside-corners check above (Δ = 0 against the backdrop-only render). `PanelGlass` and `FlatCard` draw no shadow. |
| Public artifacts free of Mac names, local paths and logs | PASS | Case-insensitive grep over the mockups/ text files for machine and model names, the home folder prefix, the account name and the scratch-folder names returns nothing. PNG metadata was stripped (the PIL info dict is empty) and JPEGs carry no EXIF. Sample data uses system apps and example.com only. |

## Pixel checks per image

| Image | Surface rendered (not blank) | No shadow outside rounded corners | Cards are one flat fill (not glass) | No fill behind titles | Labels on one line (no wraps) | Labels never touch (gap ≥ 6 pt) | Card has no rim/stroke | Accent fills stay solid on glass | Hover is flat Color.primary 0.08 (hover) | Hover is flat Color.primary 0.12 (pressed) | Hover has no rim | Hover is one shared target (no other cell changes) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| panel-empty-dark | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — | — |
| panel-empty-light | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — | — |
| panel-favorites-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-favorites-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-history-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-history-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-hover-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS |
| panel-hover-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS |
| panel-paused-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-paused-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-search-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| panel-search-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — |
| settings-capture-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |
| settings-capture-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |
| settings-general-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |
| settings-general-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |
| settings-pinboards-dark | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |
| settings-pinboards-light | PASS | PASS | PASS | PASS | PASS | PASS | PASS | — | — | — | — | — |

## How each pixel check works

- **Surface rendered (not blank)**: mean |render − backdrop-only render| inside the surface
- **No shadow outside rounded corners**: max |render − backdrop-only render| over every pixel >2 px outside the rounded surface
- **Cards are one flat fill (not glass)**: card vs no-card render: every padding pixel must equal backdrop·(1−a)+white·a for the spec a (flat ⇒ no blur, refraction or gradient)
- **No fill behind titles**: glyph-free tone inside each title box vs the pixels just left/right of it, row by row
- **Labels on one line (no wraps)**: every probed label frame height ≤ 24 pt
- **Labels never touch (gap ≥ 6 pt)**: pairwise horizontal gap of probed label frames sharing a line
- **Card has no rim/stroke**: outermost pixel column of the card fits the same flat fill (a stroke would break the fit)
- **Accent fills stay solid on glass**: selected-row and Paste fill pixels vs the same accent drawn off glass
- **Hover is flat Color.primary 0.08 (hover)**: hover vs no-hover render: plate pixels must equal base·(1−a)+primary·a with a = 0.08 × Color.primary alpha measured on the glass (0.847 Light, 0.899 Dark) = 0.068 Light / 0.072 Dark
- **Hover is flat Color.primary 0.12 (pressed)**: hover vs no-hover render: plate pixels must equal base·(1−a)+primary·a with a = 0.12 × Color.primary alpha measured on the glass (0.847 Light, 0.899 Dark) = 0.102 Light / 0.108 Dark
- **Hover has no rim**: outermost pixel column of the plate fits the same flat tint
- **Hover is one shared target (no other cell changes)**: hover vs no-hover render differ only inside the hovered row

## Measured values

**panel-empty-dark**
- Surface rendered (not blank): PASS, mean Δ = 23.0/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, n/a
- No fill behind titles: PASS, max Δ = 0.8/255
- Labels on one line (no wraps): PASS, 5 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt

**panel-empty-light**
- Surface rendered (not blank): PASS, mean Δ = 41.8/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, n/a
- No fill behind titles: PASS, max Δ = 0.7/255
- Labels on one line (no wraps): PASS, 5 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt

**panel-favorites-dark**
- Surface rendered (not blank): PASS, mean Δ = 34.7/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.52/255, max 0.52/255; implied a 0.070 (n=64752)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 12 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.51/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-favorites-light**
- Surface rendered (not blank): PASS, mean Δ = 63.8/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.55/255, max 0.55/255; implied a 0.549 (n=22345)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 12 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.50/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-history-dark**
- Surface rendered (not blank): PASS, mean Δ = 66.8/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.52/255, max 0.52/255; implied a 0.070 (n=64752)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.51/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-history-light**
- Surface rendered (not blank): PASS, mean Δ = 64.1/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.55/255, max 0.55/255; implied a 0.549 (n=22345)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.50/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-hover-dark**
- Surface rendered (not blank): PASS, mean Δ = 67.1/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.52/255, max 0.52/255; implied a 0.070 (n=64752)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.51/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills
- Hover is flat Color.primary 0.08 (hover): PASS, residual p99.5 0.52/255, max 0.52/255; implied a 0.072 (n=10848)
- Hover is flat Color.primary 0.12 (pressed): PASS, residual p99.5 0.54/255, max 0.54/255; implied a 0.107 (n=10848)
- Hover has no rim: PASS, max residual 0.49/255
- Hover is one shared target (no other cell changes): PASS, max Δ elsewhere 0.0/255

**panel-hover-light**
- Surface rendered (not blank): PASS, mean Δ = 63.7/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.55/255, max 0.55/255; implied a 0.549 (n=22345)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.50/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills
- Hover is flat Color.primary 0.08 (hover): PASS, residual p99.5 0.48/255, max 0.48/255; implied a 0.067 (n=10848)
- Hover is flat Color.primary 0.12 (pressed): PASS, residual p99.5 0.60/255, max 0.60/255; implied a 0.102 (n=10848)
- Hover has no rim: PASS, max residual 0.28/255
- Hover is one shared target (no other cell changes): PASS, max Δ elsewhere 0.0/255

**panel-paused-dark**
- Surface rendered (not blank): PASS, mean Δ = 34.9/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.52/255, max 0.52/255; implied a 0.070 (n=64752)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.51/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-paused-light**
- Surface rendered (not blank): PASS, mean Δ = 63.6/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.55/255, max 0.55/255; implied a 0.549 (n=22345)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 28 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.50/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-search-dark**
- Surface rendered (not blank): PASS, mean Δ = 34.5/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.52/255, max 0.52/255; implied a 0.070 (n=64752)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 14 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.51/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**panel-search-light**
- Surface rendered (not blank): PASS, mean Δ = 63.5/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.55/255, max 0.55/255; implied a 0.549 (n=22345)
- No fill behind titles: PASS, n/a
- Labels on one line (no wraps): PASS, 14 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.50/255
- Accent fills stay solid on glass: PASS, max Δ = 0.0/255 over 2 fills

**settings-capture-dark**
- Surface rendered (not blank): PASS, mean Δ = 65.0/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.16/255, max 0.16/255; implied a 0.071 (n=39648)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 9 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.16/255

**settings-capture-light**
- Surface rendered (not blank): PASS, mean Δ = 72.5/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.10/255, max 0.10/255; implied a nan (n=0)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 9 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.10/255

**settings-general-dark**
- Surface rendered (not blank): PASS, mean Δ = 63.6/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.16/255, max 0.16/255; implied a 0.071 (n=39648)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 12 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.16/255

**settings-general-light**
- Surface rendered (not blank): PASS, mean Δ = 73.8/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.10/255, max 0.10/255; implied a nan (n=0)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 12 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.10/255

**settings-pinboards-dark**
- Surface rendered (not blank): PASS, mean Δ = 62.8/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.07; residual p99.5 0.16/255, max 0.16/255; implied a 0.071 (n=21504)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 10 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.16/255

**settings-pinboards-light**
- Surface rendered (not blank): PASS, mean Δ = 75.1/255
- No shadow outside rounded corners: PASS, max Δ = 0.0/255
- Cards are one flat fill (not glass): PASS, spec white 0.55; residual p99.5 0.10/255, max 0.10/255; implied a nan (n=0)
- No fill behind titles: PASS, max Δ = 0.0/255
- Labels on one line (no wraps): PASS, 10 labels ok
- Labels never touch (gap ≥ 6 pt): PASS, all gaps ≥ 6 pt
- Card has no rim/stroke: PASS, max residual 0.10/255
