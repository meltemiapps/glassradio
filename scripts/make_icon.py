#!/usr/bin/env python3
"""Draws the Glass Radio app icon (no alpha) and writes every size the asset catalog needs."""
import json, math, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

S = 4096  # supersampled canvas
out = Path(sys.argv[1])

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
top, bottom, glow, accent = (0x1A, 0x2D, 0x3C), (0x0F, 0x1A, 0x24), (0x2E, 0x5A, 0x6A), (0x5C, 0xC8, 0xC8)

img = Image.new("RGB", (S, S))
px = img.load()
for y in range(S):
    row = lerp(top, bottom, y / S)
    for x in range(0, S):
        d = math.hypot(x - S * 0.22, y - 0) / (S * 0.95)
        g = max(0.0, 1 - d) ** 1.6
        px[x, y] = lerp(row, glow, g)

# Glass disc behind the mark.
disc = Image.new("L", (S, S), 0)
ImageDraw.Draw(disc).ellipse([S * 0.27, S * 0.27, S * 0.73, S * 0.73], fill=60)
img.paste(Image.new("RGB", (S, S), (0xE6, 0xF4, 0xFF)), mask=disc.filter(ImageFilter.GaussianBlur(S * 0.01)))

draw = ImageDraw.Draw(img)
cx, cy = S / 2, S / 2
w = int(S * 0.042)
for i, r in enumerate([0.13, 0.215, 0.30]):
    rr = S * r
    alpha = [255, 215, 170][i]
    col = lerp((0x0F, 0x1A, 0x24), accent, alpha / 255)
    for start in (-50, 130):
        draw.arc([cx - rr, cy - rr, cx + rr, cy + rr], start=start, end=start + 100, fill=col, width=w)
dot = S * 0.06
draw.ellipse([cx - dot, cy - dot, cx + dot, cy + dot], fill=(0xF2, 0xFA, 0xFA))

master = img.resize((1024, 1024), Image.LANCZOS).convert("RGB")
out.mkdir(parents=True, exist_ok=True)
images = []
master.save(out / "icon-1024.png")
images.append({"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"})
for size in [16, 32, 128, 256, 512]:
    for scale in [1, 2]:
        px_size = size * scale
        name = f"mac-{size}@{scale}x.png"
        master.resize((px_size, px_size), Image.LANCZOS).save(out / name)
        images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{size}x{size}"})
(out / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2))
print("wrote", len(images), "icons")
