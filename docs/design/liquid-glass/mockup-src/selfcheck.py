#!/usr/bin/env python3
"""Pixel self-check for the Fold mockups. Reads out/*.png, out/check/*.png|json. Prints JSON results."""
import json, glob, os, re, sys
import numpy as np
from PIL import Image

OUT = sys.argv[1] if len(sys.argv) > 1 else "out"
S = 2  # render scale
# Color.primary resolves to the system label colour (black/white with its own alpha); measured from the
# calibration renders rather than assumed.
_pl = np.asarray(Image.open(f"{OUT}/check/primary-light.png").convert("RGB")).astype(float).mean() / 255
_pd = np.asarray(Image.open(f"{OUT}/check/primary-dark.png").convert("RGB")).astype(float).mean() / 255
LABEL_ALPHA_LIGHT, LABEL_ALPHA_DARK = 1 - _pl, _pd   # off glass (reference only)
# The hover plate sits on the panel glass, where Color.primary can resolve differently (vibrancy).
# Measure it there: a 60 pt Color.primary swatch on the glass vs the same glass without it.
def _on_glass(mode):
    o = np.asarray(Image.open(f"{OUT}/check/primary-glass-{mode}.png").convert("RGB")).astype(float)[180:220, 260:300] / 255
    b = np.asarray(Image.open(f"{OUT}/check/primary-glass-{mode}-base.png").convert("RGB")).astype(float)[180:220, 260:300] / 255
    T = 1.0 if mode == "dark" else 0.0
    return float(np.median((o - b) / (T - b)))
GLASS_ALPHA_LIGHT, GLASS_ALPHA_DARK = _on_glass("light"), _on_glass("dark")

def img(p): return np.asarray(Image.open(p).convert("RGB")).astype(np.float64) / 255.0
def px(r): return [int(round(v * S)) for v in r]  # x, y, w, h in pixels

def rrect_mask(h, w, rect, radius, grow=0.0):
    """True inside a rounded rect (circular corners) grown by `grow` pixels."""
    x, y, rw, rh = [v * S for v in rect]
    r = radius * S + grow
    x -= grow; y -= grow; rw += 2 * grow; rh += 2 * grow
    yy, xx = np.mgrid[0:h, 0:w] + 0.5
    cx = np.clip(xx, x + r, x + rw - r); cy = np.clip(yy, y + r, y + rh - r)
    inside_box = (xx >= x) & (xx <= x + rw) & (yy >= y) & (yy <= y + rh)
    return inside_box & ((xx - cx) ** 2 + (yy - cy) ** 2 <= r * r)

def overlay_alpha(out, base, dark, target_white):
    """Solve out = base*(1-a) + T*a for a, per channel, where T is white (1) or black (0)."""
    T = 1.0 if target_white else 0.0
    denom = T - base
    ok = np.abs(denom) > 0.12
    a = np.where(ok, (out - base) / np.where(ok, denom, 1), np.nan)
    return a

def strip_alpha(full, base, rect, dark, white, inset=(2, 2)):
    x, y, w, h = px(rect)
    a = overlay_alpha(full[y:y+h, x:x+w], base[y:y+h, x:x+w], dark, white)
    return a

def overlay_fit(full, base, rects, white, want):
    """Residual of out vs the exact prediction base*(1-want)+T*want (in /255), plus the implied alpha
    on well-conditioned pixels. A flat overlay of opacity `want` gives residual <= ~1/255 everywhere."""
    T = 1.0 if white else 0.0
    res, alph = [], []
    for r in rects:
        x, y, w, h = px(r)
        o = full[y:y+h, x:x+w]; b = base[y:y+h, x:x+w]
        res.append(np.abs(o - (b * (1 - want) + T * want)).ravel())
        a = overlay_alpha(o, b, None, white); alph.append(a[~np.isnan(a)].ravel())
    res = np.concatenate(res) * 255; alph = np.concatenate(alph)
    return res, (np.median(alph) if alph.size else float("nan")), alph.size

results = []
def rec(image, rule, ok, how, value=""):
    results.append({"image": image, "rule": rule, "pass": bool(ok), "how": how, "value": value})

for jpath in sorted(glob.glob(f"{OUT}/check/*.json")):
    name = os.path.basename(jpath)[:-5]
    dark = name.endswith("-dark")
    meta = json.load(open(jpath)); F = meta["frames"]
    full = img(f"{OUT}/{name}.png"); bg = img(f"{OUT}/check/{name}-bg.png")
    H, W, _ = full.shape
    is_panel = name.startswith("panel-")
    surf_key = "panel" if is_panel else "window"
    surf = F[surf_key]; radius = 26 if is_panel else 16

    # R0: the surface actually rendered (guards against a blank glass render passing vacuously)
    inside = rrect_mask(H, W, surf, radius, grow=-6)
    dm = np.abs(full - bg).max(axis=2)[inside].mean() * 255
    rec(name, "Surface rendered (not blank)", dm > 5, "mean |render − backdrop-only render| inside the surface", f"mean Δ = {dm:.1f}/255")

    # R2: nothing drawn outside the rounded surface (shadow/glow/rim) – compare to backdrop-only render.
    outside = ~rrect_mask(H, W, surf, radius, grow=4)
    d = np.abs(full - bg).max(axis=2)[outside]
    rec(name, "No shadow outside rounded corners", d.max() <= 2/255,
        "max |render − backdrop-only render| over every pixel >2 px outside the rounded surface", f"max Δ = {d.max()*255:.1f}/255")

    # R1: only the surface is glass; cards/rows are one flat fill.
    nocard = img(f"{OUT}/check/{name}-nocard.png")
    cards = [k for k in F if k == "card" or k.startswith("scard:")]
    if cards:
        want = 0.07 if dark else 0.55
        rects = []
        for k in cards:
            x, y, w, h = F[k]
            rects += [[x + 3, y + 50, 8, h - 72], [x + 22, y + h - 9, w - 44, 6]]  # empty left/bottom padding, clear of corners and of a selected first row
        res, am, n = overlay_fit(full, nocard, rects, True, want)
        ok = np.percentile(res, 99.5) <= 1.5 and res.max() <= 3
        rec(name, "Cards are one flat fill (not glass)", ok,
            "card vs no-card render: every padding pixel must equal backdrop·(1−a)+white·a for the spec a (flat ⇒ no blur, refraction or gradient)",
            f"spec white {want}; residual p99.5 {np.percentile(res,99.5):.2f}/255, max {res.max():.2f}/255; implied a {am:.3f} (n={n})")
        x, y, w, h = cards and F[cards[0]]
        res, am, n = overlay_fit(full, nocard, [[x + 0.5, y + h * 0.4, 0.5, h * 0.2]], True, want)
        rec(name, "Card has no rim/stroke", res.max() <= 3,
            "outermost pixel column of the card fits the same flat fill (a stroke would break the fit)", f"max residual {res.max():.2f}/255")
    else:
        rec(name, "Cards are one flat fill (not glass)", True, "no card in this state (empty state)", "n/a")

    # R3: no background behind titles (chips unselected, empty-state title, window title, sidebar labels except selected)
    title_keys = [k for k in F if k.startswith("label:wintitle") or k == "label:empty"]
    if title_keys:
        worst = 0
        for k in title_keys:
            x, y, w, h = px(F[k])
            ring_l = full[y:y+h, max(x-10,0):x-3]; ring_r = full[y:y+h, x+w+3:x+w+10]
            inside = full[y:y+h, x:x+w]
            # background estimate inside = per-row brightest (light) / darkest (dark) quartile is glyph-free
            rows_in = np.median(inside, axis=1); rows_out = np.median(np.concatenate([ring_l, ring_r], axis=1), axis=1)
            # compare the most common (glyph-free) colour instead of median when text is dense
            q = (inside.mean(axis=2).min(axis=1) if dark else inside.mean(axis=2).max(axis=1))  # glyph-free pixel per row
            qo = rows_out.mean(axis=1)
            worst = max(worst, float(np.abs(q - qo).max()))
        rec(name, "No fill behind titles", worst <= 3/255,
            "glyph-free tone inside each title box vs the pixels just left/right of it, row by row", f"max Δ = {worst*255:.1f}/255")
    else:
        rec(name, "No fill behind titles", True, "fold has no section titles; no title boxes in this state", "n/a")

    # R4: hover tint
    if "hover" in F:
        nh = img(f"{OUT}/check/{name}-nohover.png"); pr = img(f"{OUT}/check/{name}-pressed.png")
        x, y, w, h = F["hover"]
        for label, im, spec in [("hover", full, 0.08), ("pressed", pr, 0.12)]:
            LABEL_ALPHA = GLASS_ALPHA_DARK if dark else GLASS_ALPHA_LIGHT
            want = spec * LABEL_ALPHA
            res, am, n = overlay_fit(im, nh, [[x + 2, y + 12, 4, h - 24], [x + 50, y + 2, w - 120, 4]], dark, want)
            ok = np.percentile(res, 99.5) <= 1.5 and res.max() <= 3
            rec(name, f"Hover is flat Color.primary {spec} ({label})", ok,
                f"hover vs no-hover render: plate pixels must equal base·(1−a)+primary·a with a = {spec} × Color.primary alpha measured on the glass {LABEL_ALPHA:.3f} = {want:.3f}",
                f"residual p99.5 {np.percentile(res,99.5):.2f}/255, max {res.max():.2f}/255; implied a {am:.3f} (n={n})")
        res, am, n = overlay_fit(full, nh, [[x + 0.5, y + h * 0.3, 0.5, h * 0.4]], dark, 0.08 * (GLASS_ALPHA_DARK if dark else GLASS_ALPHA_LIGHT))
        rec(name, "Hover has no rim", res.max() <= 3, "outermost pixel column of the plate fits the same flat tint", f"max residual {res.max():.2f}/255")
        mask = np.ones(full.shape[:2], bool); X, Y, Wd, Hd = px(F["hover"]); mask[Y:Y+Hd, X:X+Wd] = False
        dd = np.abs(full - nh).max(axis=2)[mask].max()
        rec(name, "Hover is one shared target (no other cell changes)", dd <= 1/255,
            "hover vs no-hover render differ only inside the hovered row", f"max Δ elsewhere {dd*255:.1f}/255")

    # R6: solid accent fills (selected row, Paste) are not altered by the glass
    if is_panel and "paste" in F:
        acc = np.asarray(Image.open(f"{OUT}/check/accent-{'dark' if dark else 'light'}.png").convert("RGB")).astype(float)[20, 20] / 255
        sel = [k for k in F if k.startswith("row:")]
        pts = []
        x, y, w, h = F["paste"]; pts.append(full[int((y + 3) * S), int((x + w / 2) * S)])
        for k in sel:
            rx, ry, rw, rh = F[k]
            p = full[int((ry + 3) * S), int((rx + rw - 70) * S)]
            if np.abs(p - acc).max() < 0.2: pts.append(p)
        d = max(float(np.abs(p - acc).max()) for p in pts) * 255
        rec(name, "Accent fills stay solid on glass", d <= 3 and len(pts) >= 2,
            "selected-row and Paste fill pixels vs the same accent drawn off glass", f"max Δ = {d:.1f}/255 over {len(pts)} fills")

    # R5: labels single-line and gaps ≥ 6 pt
    labels = {k: v for k, v in F.items() if k.startswith("label:")}
    tall = [k for k, (x, y, w, h) in labels.items() if h > 24]
    rec(name, "Labels on one line (no wraps)", not tall, "every probed label frame height ≤ 24 pt", ", ".join(tall) or f"{len(labels)} labels ok")
    bad = []
    items = list(labels.items())
    for i in range(len(items)):
        for j in range(i + 1, len(items)):
            (ka, (ax, ay, aw, ah)), (kb, (bx, by, bw, bh)) = items[i], items[j]
            ov = min(ay + ah, by + bh) - max(ay, by)
            if ov < 0.5 * min(ah, bh): continue
            gap = max(bx - (ax + aw), ax - (bx + bw))
            if gap < 6: bad.append(f"{ka}|{kb} gap {gap:.1f}")
    rec(name, "Labels never touch (gap ≥ 6 pt)", not bad, "pairwise horizontal gap of probed label frames sharing a line", "; ".join(bad) or "all gaps ≥ 6 pt")

print(json.dumps({"calibration": {"primary_off_glass": [LABEL_ALPHA_LIGHT, LABEL_ALPHA_DARK],
                                    "primary_on_glass": [GLASS_ALPHA_LIGHT, GLASS_ALPHA_DARK]},
                  "results": results}, indent=1))
