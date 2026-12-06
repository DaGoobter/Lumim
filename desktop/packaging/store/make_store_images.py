#!/usr/bin/env python3
"""Store listing images: a headline about the app beside a framed screenshot of it, Huefin colours, 1920x1080.
Usage: make_store_images.py <screenshots folder> <output folder>"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
shots, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True)
FONTS = os.path.join(os.path.dirname(__file__), "..", "..", "src", "main", "resources", "fonts")
def font(w, size): return ImageFont.truetype(os.path.join(FONTS, f"Sora-{w}.ttf"), size)
W, H = 1920, 1080
HUES = {"home": (255, 77, 109), "library": (61, 169, 255), "live": (255, 228, 92), "search": (255, 166, 43), "downloads": (62, 240, 160), "violet": (155, 92, 255)}

def background(hue):
    img = Image.new("RGB", (W, H), (7, 6, 15))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0)); g = ImageDraw.Draw(glow)
    g.ellipse([-300, -400, 900, 700], fill=hue + (150,)); g.ellipse([1300, 600, 2300, 1500], fill=HUES["violet"] + (90,))
    glow = glow.filter(ImageFilter.GaussianBlur(220)); img.paste(glow, (0, 0), glow)
    return img

def wrap(d, text, f, width):
    lines, line = [], ""
    for word in text.split():
        t = (line + " " + word).strip()
        if d.textlength(t, font=f) > width and line: lines.append(line); line = word
        else: line = t
    return lines + [line]

def card(name, hue, eyebrow, title, body, shot):
    img = background(hue); d = ImageDraw.Draw(img, "RGBA")
    # Screenshot, framed: rounded corners, a fine edge and a soft shadow, to the right.
    s = Image.open(os.path.join(shots, shot)).convert("RGB")
    sw = 1180; sh = int(s.height * sw / s.width); s = s.resize((sw, sh), Image.LANCZOS)
    x, y = W - sw - 70, (H - sh) // 2
    mask = Image.new("L", (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw, sh], 26, fill=255)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0)); ImageDraw.Draw(shadow).rounded_rectangle([x - 10, y + 20, x + sw + 10, y + sh + 40], 30, fill=(0, 0, 0, 200))
    shadow = shadow.filter(ImageFilter.GaussianBlur(30)); img.paste(shadow, (0, 0), shadow)
    img.paste(s, (x, y), mask)
    d.rounded_rectangle([x, y, x + sw, y + sh], 26, outline=(255, 255, 255, 40), width=2)
    # Words, to the left.
    lx, width = 90, x - 90 - 70
    d.text((lx, 300), eyebrow.upper(), font=font(700, 24), fill=hue)
    ty = 350
    for ln in wrap(d, title, font(800, 64), width): d.text((lx, ty), ln, font=font(800, 64), fill=(255, 255, 255)); ty += 78
    ty += 24
    for ln in wrap(d, body, font(400, 28), width): d.text((lx, ty), ln, font=font(400, 28), fill=(196, 192, 214)); ty += 42
    img.save(os.path.join(out, name), optimize=True)

card("1 Huefin Home.png", HUES["home"], "Huefin for Jellyfin", "Your library, at its best",
     "Movies, shows, music and live TV from your own Jellyfin server, in one beautiful app.", "home.png")
card("2 Huefin Movie.png", HUES["library"], "Best quality", "Played as it was made",
     "4K, HDR10, HLG and Dolby Vision with no conversion. Lossless audio and every subtitle format.", "item-m0.png")
card("3 Huefin Show.png", HUES["downloads"], "Shows", "Binge, the easy way",
     "Pick up where you left off on any device. Skip intros, let Up Next roll on, and download seasons for later.", "item-s1.png")
card("4 Huefin Live TV.png", HUES["live"], "Live TV", "Live TV and recordings",
     "Watch your channels, see what's on next and record shows, straight from your server.", "live.png")
print(sorted(os.listdir(out)))
