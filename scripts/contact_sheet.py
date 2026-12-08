#!/usr/bin/env python3
"""contact_sheet.py <dir> <prefix> <out.png> [width]: tiles <prefix>-*.png into one image for review."""
import glob, sys
from PIL import Image, ImageDraw
d, prefix, out = sys.argv[1:4]
w = int(sys.argv[4]) if len(sys.argv) > 4 else 420
files = sorted(glob.glob(f"{d}/{prefix}-*.png"))
ims = [Image.open(f).convert("RGB") for f in files]
h = int(w * ims[0].height / ims[0].width)
cols = 4 if ims[0].width > ims[0].height else 7
rows = (len(ims) + cols - 1) // cols
sheet = Image.new("RGB", (cols * w, rows * (h + 22)), "white")
dr = ImageDraw.Draw(sheet)
for i, (f, im) in enumerate(zip(files, ims)):
    x, y = (i % cols) * w, (i // cols) * (h + 22)
    sheet.paste(im.resize((w, h)), (x, y + 22))
    dr.text((x + 4, y + 4), f.split("/")[-1], fill="black")
sheet.save(out)
