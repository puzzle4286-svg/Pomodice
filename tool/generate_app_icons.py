#!/usr/bin/env python3
"""Generates the launcher icons (Flat = default, Neon, Grayscale) from one
spec: a die showing three, inside a rounded-square progress ring that is
70 % full (the timer's own shape).

Writes, relative to the project root:
- Adaptive icons (Android 8+): vector foregrounds, a shared monochrome
  layer (Android 13 themed icons) and background colours.
- PNG fallbacks for Android 7 (mipmap-*dpi).
- The Windows icon (windows/runner/resources/app_icon.ico, Flat).
- The Linux icons (linux/packaging/pomodice{,_neon,_grayscale}.png, 512 px).

Run after changing the design:  python3 tool/generate_app_icons.py
Needs Pillow.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"

# Adaptive icon canvas is 108 x 108 dp; launchers may mask everything
# outside a centred circle of 66 dp, so the ring (with glow) stays inside it.
CANVAS = 108
C = CANVAS / 2
SIDE = 44.0  # ring, measured on the stroke's centre line
RADIUS = SIDE * 14 / 64
STROKE = SIDE * 7 / 64
PIP_R = SIDE * 5.5 / 64
PIP_OFF = SIDE * 15 / 64
PROGRESS = 0.7

PIPS = [(C - PIP_OFF, C - PIP_OFF), (C, C), (C + PIP_OFF, C + PIP_OFF)]

VARIANTS = {
    # name: (background, resource suffix, ring, pips)
    "flat": ("1F1B1B", "", "E53935", "26A69A"),
    "neon": ("070505", "_neon", "FF5252", "1DE9B6"),
    # Flat's design with every colour turned to its grey.
    "grayscale": ("1C1C1C", "_grayscale", None, None),
}
NEON_GLOW = "FF1744"


def gray(color):
    """[color] as the grey of equal luminance (Rec. 709, as in the app)."""
    r, g, b = (int(color[i:i + 2], 16) for i in (0, 2, 4))
    v = round(0.2126 * r + 0.7152 * g + 0.0722 * b)
    return f"{v:02X}" * 3


def shapes(variant):
    """Layers, back to front:
    ("ring", colour, alpha, width, trim) or ("pip", (x, y), r, colour, alpha).
    """
    if variant == "grayscale":
        out = []
        for s in shapes("flat"):
            if s[0] == "ring":
                k, c, a, w, t = s
                out.append((k, c if c == "FFFFFF" else gray(c), a, w, t))
            else:
                k, p, r, c, a = s
                out.append((k, p, r, gray(c), a))
        return out
    _, _, ring, pip = VARIANTS[variant]
    out = []
    if variant == "neon":
        out.append(("ring", NEON_GLOW, 0.12, STROKE, 1.0))
        out.append(("ring", NEON_GLOW, 0.12, STROKE * 17 / 7, PROGRESS))
        out.append(("ring", NEON_GLOW, 0.28, STROKE * 10 / 7, PROGRESS))
        out.append(("ring", ring, 1.0, STROKE * 4.5 / 7, PROGRESS))
        for p in PIPS:
            out.append(("pip", p, PIP_R * 1.8, pip, 0.2))
        for p in PIPS:
            out.append(("pip", p, PIP_R * 0.9, pip, 1.0))
    else:
        out.append(("ring", "FFFFFF", 0.1, STROKE, 1.0))
        out.append(("ring", ring, 1.0, STROKE, PROGRESS))
        for p in PIPS:
            out.append(("pip", p, PIP_R, pip, 1.0))
    return out


# ---------------------------------------------------------------- geometry


def f(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def ring_path():
    """Rounded square, clockwise from the top centre (where progress
    starts), so trimPathEnd draws the filled part."""
    h, r = SIDE / 2, RADIUS
    x0, y0, x1, y1 = C - h, C - h, C + h, C + h
    return (
        f"M{f(C)},{f(y0)} H{f(x1 - r)} A{f(r)},{f(r)} 0 0 1 {f(x1)},{f(y0 + r)} "
        f"V{f(y1 - r)} A{f(r)},{f(r)} 0 0 1 {f(x1 - r)},{f(y1)} "
        f"H{f(x0 + r)} A{f(r)},{f(r)} 0 0 1 {f(x0)},{f(y1 - r)} "
        f"V{f(y0 + r)} A{f(r)},{f(r)} 0 0 1 {f(x0 + r)},{f(y0)} H{f(C)}"
    )


def ring_points(trim, steps=400):
    """The same path as points, cut at [trim] of its length."""
    h, r = SIDE / 2, RADIUS
    x0, y0, x1, y1 = C - h, C - h, C + h, C + h
    pts = []

    def line(a, b):
        for i in range(steps // 8 + 1):
            t = i / (steps // 8)
            pts.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))

    def arc(cx, cy, start):
        for i in range(steps // 8 + 1):
            ang = math.radians(start + 90 * i / (steps // 8))
            pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))

    line((C, y0), (x1 - r, y0))
    arc(x1 - r, y0 + r, -90)
    line((x1, y0 + r), (x1, y1 - r))
    arc(x1 - r, y1 - r, 0)
    line((x1 - r, y1), (x0 + r, y1))
    arc(x0 + r, y1 - r, 90)
    line((x0, y1 - r), (x0, y0 + r))
    arc(x0 + r, y0 + r, 180)
    line((x0 + r, y0), (C, y0))

    total = sum(math.dist(a, b) for a, b in zip(pts, pts[1:]))
    want, run, out = total * trim, 0.0, [pts[0]]
    for a, b in zip(pts, pts[1:]):
        d = math.dist(a, b)
        if run + d >= want:
            t = (want - run) / d if d else 0
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            return out
        run += d
        out.append(b)
    return out


def circle_path(x, y, r):
    return (
        f"M{f(x - r)},{f(y)} A{f(r)},{f(r)} 0 1 0 {f(x + r)},{f(y)} "
        f"A{f(r)},{f(r)} 0 1 0 {f(x - r)},{f(y)} Z"
    )


# ---------------------------------------------------------------- vectors


def vector(paths):
    body = "\n".join(paths)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/generate_app_icons.py; do not edit by hand. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
{body}
</vector>
"""


def vector_path(shape):
    if shape[0] == "ring":
        _, color, alpha, width, trim = shape
        trim_attr = "" if trim >= 1 else f' android:trimPathEnd="{f(trim)}"'
        return (
            f'    <path android:strokeColor="#{color}" '
            f'android:strokeAlpha="{f(alpha)}" android:strokeWidth="{f(width)}"\n'
            f'        android:strokeLineCap="round"{trim_attr}\n'
            f'        android:pathData="{ring_path()}" />'
        )
    _, (x, y), r, color, alpha = shape
    return (
        f'    <path android:fillColor="#{color}" '
        f'android:fillAlpha="{f(alpha)}"\n'
        f'        android:pathData="{circle_path(x, y, r)}" />'
    )


def monochrome():
    """Themed icon: a faint track, the filled part and the pips."""
    return vector([
        vector_path(("ring", "000000", 0.3, STROKE, 1.0)),
        vector_path(("ring", "000000", 1.0, STROKE, PROGRESS)),
        *(vector_path(("pip", p, PIP_R, "000000", 1.0)) for p in PIPS),
    ])


def adaptive(variant):
    suffix = VARIANTS[variant][1]
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/generate_app_icons.py; do not edit by hand. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher{suffix}_background" />
    <foreground android:drawable="@drawable/ic_launcher{suffix}_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
"""


# ---------------------------------------------------------------- bitmaps

SUPERSAMPLE = 8


def rgba(color, alpha):
    return tuple(int(color[i:i + 2], 16) for i in (0, 2, 4)) + (round(alpha * 255),)


def render(variant, size, view=72):
    """Full-bleed square of the central [view] dp, rounded like a legacy
    launcher icon."""
    bg = VARIANTS[variant][0]
    big = size * SUPERSAMPLE
    scale = big / view
    off = (CANVAS - view) / 2

    def px(p):
        return ((p[0] - off) * scale, (p[1] - off) * scale)

    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    for s in shapes(variant):
        layer = Image.new("RGBA", (big, big), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        if s[0] == "ring":
            _, color, alpha, width, trim = s
            # Stamping round dabs along the path gives smooth edges and
            # round caps; the layer is opaque, so overlaps don't add up.
            w = width * scale
            for x, y in (px(p) for p in ring_points(trim, steps=2400)):
                d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=rgba(color, 1))
            if alpha < 1:
                a = layer.getchannel("A").point(lambda v: round(v * alpha))
                layer.putalpha(a)
        else:
            _, p, r, color, alpha = s
            x, y = px(p)
            r *= scale
            d.ellipse([x - r, y - r, x + r, y + r], fill=rgba(color, alpha))
        img = Image.alpha_composite(img, layer)

    base = Image.new("RGBA", (big, big), rgba(bg, 1))
    base = Image.alpha_composite(base, img)
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, big - 1, big - 1], big * 0.22, fill=255)
    out = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)
    return out.resize((size, size), Image.LANCZOS)


DENSITIES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def main():
    (RES / "drawable").mkdir(exist_ok=True)
    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)

    colors = [
        '<?xml version="1.0" encoding="utf-8"?>',
        "<!-- Generated by tool/generate_app_icons.py; do not edit by hand. -->",
        "<resources>",
    ]
    for variant, (bg, suffix, _, _) in VARIANTS.items():
        name = f"ic_launcher{suffix}"
        paths = [vector_path(s) for s in shapes(variant)]
        (RES / f"drawable/{name}_foreground.xml").write_text(vector(paths))
        (anydpi / f"{name}.xml").write_text(adaptive(variant))
        colors.append(f'    <color name="{name}_background">#FF{bg}</color>')
        for density, size in DENSITIES.items():
            render(variant, size).save(RES / f"mipmap-{density}/{name}.png")
    colors.append("</resources>")
    (RES / "values/ic_launcher_colors.xml").write_text("\n".join(colors) + "\n")
    (RES / "drawable/ic_launcher_monochrome.xml").write_text(monochrome())

    ico = render("flat", 256)
    ico.save(
        ROOT / "windows/runner/resources/app_icon.ico",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    (ROOT / "linux/packaging").mkdir(exist_ok=True)
    for variant, (_, suffix, _, _) in VARIANTS.items():
        render(variant, 512).save(ROOT / f"linux/packaging/pomodice{suffix}.png")


if __name__ == "__main__":
    main()
