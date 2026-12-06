#!/usr/bin/env python3
"""Draws original artwork for the Store screenshots' invented catalogue: soft gradient landscapes with the title.
Reads the item list from store-mock.js --dump on stdin; writes <id>_<type>.png into the folder given."""
import json, math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

out = sys.argv[1]; os.makedirs(out, exist_ok=True)
items = json.load(sys.stdin)
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
PALETTES = [((255, 94, 120), (40, 18, 70)), ((255, 166, 43), (60, 20, 50)), ((62, 240, 160), (10, 40, 70)), ((61, 169, 255), (20, 14, 60)),
            ((155, 92, 255), (25, 10, 45)), ((255, 228, 92), (80, 30, 40)), ((80, 220, 255), (14, 30, 50)), ((255, 120, 200), (35, 12, 55))]

def font(size): return ImageFont.truetype(FONT, size)

def scene(w, h, seed):
    r = random.Random(seed)
    top, bottom = PALETTES[seed % len(PALETTES)]
    img = Image.new("RGB", (w, h))
    px = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        px.line([(0, y), (w, y)], fill=tuple(int(bottom[i] * t + top[i] * (1 - t) * 0.85 + 10) for i in range(3)))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0)); g = ImageDraw.Draw(glow)
    cx, cy, rad = r.uniform(0.25, 0.75) * w, r.uniform(0.2, 0.45) * h, min(w, h) * r.uniform(0.12, 0.2)
    g.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=(255, 240, 220, 200))
    glow = glow.filter(ImageFilter.GaussianBlur(min(w, h) / 25))
    img.paste(glow, (0, 0), glow)
    d = ImageDraw.Draw(img, "RGBA")
    for layer in range(4):   # hills, back to front, darker each time
        base = h * (0.55 + layer * 0.11); amp = h * r.uniform(0.04, 0.1); freq = r.uniform(1.5, 3.5); ph = r.uniform(0, 6)
        pts = [(x, base + amp * math.sin(freq * x / w * math.pi * 2 + ph)) for x in range(0, w + 8, 8)]
        shade = tuple(int(c * (0.55 - layer * 0.12)) for c in bottom)
        d.polygon(pts + [(w, h), (0, h)], fill=shade + (235,))
    return img

def titled(img, text, size_ratio=0.09, at=0.82):
    w, h = img.size; d = ImageDraw.Draw(img)
    size = int(w * size_ratio)
    words = text.split(); lines = []; line = ""
    while words:
        test = (line + " " + words[0]).strip()
        if d.textlength(test, font=font(size)) > w * 0.86 and line: lines.append(line); line = ""
        else: line = test; words.pop(0)
    lines.append(line)
    y = h * at - (len(lines) - 1) * size * 0.6
    for ln in lines:
        tw = d.textlength(ln, font=font(size))
        d.text(((w - tw) / 2 + 3, y + 3), ln, font=font(size), fill=(0, 0, 0, 120))
        d.text(((w - tw) / 2, y), ln, font=font(size), fill=(255, 255, 255))
        y += size * 1.15
    return img

def logo(text):
    f = font(110); w = int(ImageDraw.Draw(Image.new("RGB", (1, 1))).textlength(text, font=f)) + 20
    img = Image.new("RGBA", (w, 150), (0, 0, 0, 0)); ImageDraw.Draw(img).text((10, 10), text, font=f, fill=(255, 255, 255, 255))
    return img

for k, it in enumerate(items):
    i, name, typ = it["Id"], it["Name"] or "", it["Type"]
    seed = sum(map(ord, i)) + k
    if typ in ("Movie", "Series", "Season", "Playlist", "CollectionFolder"):
        titled(scene(600, 900, seed), name if typ != "Season" else "Harbor Lights", 0.1).save(f"{out}/{i}_Primary.png")
        scene(1920, 1080, seed).save(f"{out}/{i}_Backdrop.png")
        scene(1280, 720, seed).save(f"{out}/{i}_Thumb.png")
        if it.get("Logo") or typ == "Series": logo(name).save(f"{out}/{i}_Logo.png")
    elif typ == "Episode":
        scene(640, 360, seed).save(f"{out}/{i}_Primary.png")
    elif typ in ("MusicAlbum", "Audio"):
        titled(scene(800, 800, 3), "Blue Hour", 0.11, 0.7).save(f"{out}/{i}_Primary.png")
    elif typ == "TvChannel":
        img = Image.new("RGB", (400, 400), PALETTES[k % 8][1]); titled(img, name, 0.11, 0.42).save(f"{out}/{i}_Primary.png")
    else:
        scene(1280, 720, seed).save(f"{out}/{i}_Primary.png")
# The album's own id, and the show's seasons and episodes share the show's backdrop.
titled(scene(800, 800, 3), "Blue Hour", 0.11, 0.7).save(f"{out}/al1_Primary.png")
scene(1920, 1080, sum(map(ord, "s1"))).save(f"{out}/bs_Backdrop.png")
print(len(os.listdir(out)), "pictures")
