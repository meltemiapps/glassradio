#!/usr/bin/env python3
"""Builds the Apple TV app icon (two parallax layers) and Top Shelf images from the app's own icon,
App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png, so every platform shows the same art.

Back layer: the icon stretched to fill the wide frame and blurred, so its blue backdrop runs edge to edge. Front
layer: the icon itself with its edges feathered to transparency, so the glass radio floats over the back when the
icon is focused. Writes TV/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets.
"""
import json, math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "TV/Resources/Assets.xcassets"
BRAND = OUT / "App Icon & Top Shelf Image.brandassets"
INFO = {"author": "xcode", "version": 1}
SOURCE = ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
top, bottom, glow, accent = (0x1A, 0x2D, 0x3C), (0x0F, 0x1A, 0x24), (0x2E, 0x5A, 0x6A), (0x5C, 0xC8, 0xC8)

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def backdrop(w, h, disc=True, glow_x=0.22):
    img = Image.new("RGB", (w, h))
    px = img.load()
    span = max(w, h) * 0.95
    for y in range(h):
        row = lerp(top, bottom, y / h)
        for x in range(w):
            g = max(0.0, 1 - math.hypot(x - w * glow_x, y) / span) ** 1.6
            px[x, y] = lerp(row, glow, g)
    if disc:
        m = Image.new("L", (w, h), 0)
        r = h * 0.36
        ImageDraw.Draw(m).ellipse([w / 2 - r, h / 2 - r, w / 2 + r, h / 2 + r], fill=60)
        img.paste(Image.new("RGB", (w, h), (0xE6, 0xF4, 0xFF)), mask=m.filter(ImageFilter.GaussianBlur(h * 0.012)))
    return img

def mark(w, h, cx=None, scale=1.0):
    """The radio-wave mark on transparency, drawn 4x and scaled down."""
    k = 4
    W, H = w * k, h * k
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = (cx if cx is not None else w / 2) * k
    cy = H / 2
    unit = H * 0.78 * scale  # the square icon's mark spans ~0.6 of its side
    lw = int(unit * 0.042 / 0.78 * 0.78)
    for i, r in enumerate([0.13, 0.215, 0.30]):
        rr = unit * r / 0.78 * 0.78
        col = lerp((0x0F, 0x1A, 0x24), accent, [255, 215, 170][i] / 255) + (255,)
        for start in (-50, 130):
            d.arc([cx - rr, cy - rr, cx + rr, cy + rr], start=start, end=start + 100, fill=col, width=lw)
    dot = unit * 0.06
    d.ellipse([cx - dot, cy - dot, cx + dot, cy + dot], fill=(0xF2, 0xFA, 0xFA, 255))
    return img.resize((w, h), Image.LANCZOS)

def art_back(w, h):
    """The icon's own blue backdrop, run edge to edge: each row takes the colour of the icon's outer edges, and a soft
    glow sits behind the radio as it does in the icon."""
    src = Image.open(SOURCE).convert("RGB")
    edges = Image.new("RGB", (2, src.height))
    edges.paste(src.crop((0, 0, 24, src.height)).resize((1, src.height), Image.BOX), (0, 0))
    edges.paste(src.crop((src.width - 24, 0, src.width, src.height)).resize((1, src.height), Image.BOX), (1, 0))
    column = edges.resize((1, src.height), Image.BOX)
    back = column.resize((w, h), Image.BICUBIC)
    centre = src.crop((0, 0, src.width, src.height)).resize((1, 1), Image.BOX).getpixel((0, 0))
    glow = Image.new("L", (w, h), 0)
    r = h * 0.7
    ImageDraw.Draw(glow).ellipse([w / 2 - r * 1.3, h / 2 - r, w / 2 + r * 1.3, h / 2 + r], fill=150)
    back.paste(Image.new("RGB", (w, h), centre), mask=glow.filter(ImageFilter.GaussianBlur(h * 0.25)))
    return back

def art_front(w, h, fill=1.0):
    """The icon at fill x height, centred on transparency, its square edges feathered away."""
    side = round(h * fill)
    icon = Image.open(SOURCE).convert("RGBA").resize((side, side), Image.LANCZOS)
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).rounded_rectangle([side * 0.12, side * 0.08, side * 0.88, side * 0.92], radius=side * 0.3, fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(side * 0.07))
    icon.putalpha(mask)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.alpha_composite(icon, ((w - side) // 2, (h - side) // 2))
    return out

def imageset(path, images):
    path.mkdir(parents=True, exist_ok=True)
    entries = []
    for scale, img in images:
        name = f"{path.stem}@{scale}.png"
        img.save(path / name)
        entries.append({"filename": name, "idiom": "tv", "scale": scale})
    (path / "Contents.json").write_text(json.dumps({"images": entries, "info": INFO}, indent=2))

def stack(name, size, scales):
    s = BRAND / f"{name}.imagestack"
    layers = []
    for layer in ("Front", "Back"):
        ldir = s / f"{layer}.imagestacklayer"
        ldir.mkdir(parents=True, exist_ok=True)
        (ldir / "Contents.json").write_text(json.dumps({"info": INFO}, indent=2))
        imgs = []
        for sc in scales:
            w, h = size[0] * sc, size[1] * sc
            imgs.append((f"{sc}x", art_front(w, h) if layer == "Front" else art_back(w, h)))
        imageset(ldir / "Content.imageset", imgs)
        layers.append({"filename": f"{layer}.imagestacklayer"})
    (s / "Contents.json").write_text(json.dumps({"layers": layers, "info": INFO}, indent=2))

def shelf(name, size):
    imgs = []
    for sc in (1, 2):
        w, h = size[0] * sc, size[1] * sc
        base = art_back(w, h).convert("RGBA")
        base.alpha_composite(art_front(w, h))
        imgs.append((f"{sc}x", base.convert("RGB")))
    imageset(BRAND / f"{name}.imageset", imgs)

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "Contents.json").write_text(json.dumps({"info": INFO}, indent=2))
    stack("App Icon", (400, 240), (1, 2))
    stack("App Icon - App Store", (1280, 768), (1,))
    shelf("Top Shelf Image", (1920, 720))
    shelf("Top Shelf Image Wide", (2320, 720))
    (BRAND / "Contents.json").write_text(json.dumps({"assets": [
        {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
        {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
        {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
        {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"},
    ], "info": INFO}, indent=2))
    acc = OUT / "AccentColor.colorset"
    acc.mkdir(exist_ok=True)
    (acc / "Contents.json").write_text(json.dumps({"colors": [{"idiom": "universal", "color": {"color-space": "srgb",
        "components": {"red": "0x5C", "green": "0xC8", "blue": "0xC8", "alpha": "1.000"}}}], "info": INFO}, indent=2))
    print("wrote", BRAND)
