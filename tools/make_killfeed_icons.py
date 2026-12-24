"""Draws the kill feed's own icons as smooth anti-aliased PNGs (supersampled, then reduced) and prints them as a Luau table of base64.
Usage: python tools/make_killfeed_icons.py [preview.png]
Weapons are 270x90 and point right (toward the victim); the condition icons are 64x64. White (or tinted) on transparent."""
import base64, io, math, sys
from PIL import Image, ImageDraw, ImageOps

SS = 6
W = (255, 255, 255, 255)
CUT = (255, 255, 255, 0)

def canvas(w, h):
    im = Image.new("RGBA", (w * SS, h * SS), (255, 255, 255, 0)); return im, ImageDraw.Draw(im)
def s(v): return v * SS
def pts(points): return [(s(x), s(y)) for x, y in points]
def bez(p0, p1, p2, n=24):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0], (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]) for t in [i / n for i in range(n + 1)]]
def rrect(d, box, r, fill): d.rounded_rectangle([s(box[0]), s(box[1]), s(box[2]), s(box[3])], radius=s(r), fill=fill)
def ellipse(d, box, fill): d.ellipse([s(box[0]), s(box[1]), s(box[2]), s(box[3])], fill=fill)
def line(d, a, b, width, fill):
    d.line([s(a[0]), s(a[1]), s(b[0]), s(b[1])], fill=fill, width=int(s(width)))
    for p in (a, b): ellipse(d, (p[0] - width / 2, p[1] - width / 2, p[0] + width / 2, p[1] + width / 2), fill)
def finish(im, size): return im.resize(size, Image.LANCZOS)

def knife():
    im, d = canvas(270, 90)
    blade = [(8, 41), (24, 32), (48, 26)] + [(160, 26)] + [(160, 58)] + bez((160, 58), (84, 70), (8, 41))
    d.polygon(pts(blade), fill=W)
    line(d, (44, 40), (150, 40), 3, (255, 255, 255, 80))           # fuller: a shallow groove
    rrect(d, (155, 14, 171, 76), 7, W)                              # guard
    rrect(d, (170, 28, 248, 60), 11, W)                             # handle
    for x in range(184, 238, 12): rrect(d, (x, 32, x + 4, 56), 2, CUT)   # grip slits
    ellipse(d, (238, 30, 262, 58), W)                               # pommel
    ellipse(d, (246, 38, 254, 50), CUT)                             # lanyard hole
    return ImageOps.mirror(finish(im, (270, 90)))

def gun():
    im, d = canvas(270, 90)
    rrect(d, (10, 16, 198, 48), 9, W)                               # slide
    rrect(d, (0, 26, 16, 40), 4, W)                                 # muzzle
    d.polygon(pts([(26, 17), (32, 8), (42, 8), (44, 17)]), fill=W)  # front sight
    d.polygon(pts([(168, 17), (172, 9), (186, 9), (188, 17)]), fill=W)  # rear sight
    for x in range(146, 190, 9): rrect(d, (x, 21, x + 3.5, 44), 1.5, CUT)   # serrations
    d.polygon(pts([(58, 48), (198, 48), (206, 60), (150, 60), (58, 56)]), fill=W)   # frame
    ellipse(d, (92, 50, 152, 84), W); ellipse(d, (100, 50, 144, 76), CUT)           # trigger guard
    rrect(d, (118, 56, 125, 72), 3, W)                                              # trigger
    d.polygon(pts([(158, 48), (206, 48), (230, 88), (180, 88)]), fill=W)            # grip
    for gx in range(176, 214, 9):
        for gy in range(58, 84, 9): ellipse(d, (gx + (gy - 58) * .35, gy, gx + (gy - 58) * .35 + 3.4, gy + 3.4), CUT)   # stippling
    return ImageOps.mirror(finish(im, (270, 90)))

def skull():
    im, d = canvas(64, 64)
    ellipse(d, (8, 3, 56, 46), W); rrect(d, (18, 36, 46, 60), 7, W)
    ellipse(d, (14, 20, 29, 36), CUT); ellipse(d, (35, 20, 50, 36), CUT)
    d.polygon(pts([(32, 33), (27, 42), (37, 42)]), fill=CUT)
    for x in (26, 31, 36): rrect(d, (x, 47, x + 2.4, 58), 1, CUT)
    return finish(im, (64, 64))

def thrown():
    im, d = canvas(64, 64)
    knife = Image.new("RGBA", im.size, (255, 255, 255, 0)); kd = ImageDraw.Draw(knife)
    kd.polygon(pts([(62, 32), (44, 24), (22, 24), (22, 40), (44, 40)]), fill=(255, 196, 96, 255))
    rrect(kd, (18, 19, 24, 45), 2, (255, 196, 96, 255)); rrect(kd, (4, 27, 19, 37), 4, (255, 196, 96, 255))
    knife = knife.rotate(24, resample=Image.BICUBIC, center=(s(36), s(32)))
    im.alpha_composite(knife)
    for i, (y, x0, x1, a) in enumerate([(18, 2, 20, 230), (31, 0, 14, 170), (44, 4, 22, 110)]):
        line(d, (x0 + 1, y), (x1, y), 3, (255, 196, 96, a))
    return finish(im, (64, 64))

def air():
    im, d = canvas(64, 64)
    c = (128, 212, 255, 255)
    d.polygon(pts([(32, 3), (56, 29), (41, 29), (41, 49), (23, 49), (23, 29), (8, 29)]), fill=c)
    for p in [(32, 3), (56, 29), (8, 29)]: ellipse(d, (p[0] - 2.5, p[1] - 2.5, p[0] + 2.5, p[1] + 2.5), c)
    rrect(d, (6, 54, 24, 59), 2.5, c); rrect(d, (30, 54, 58, 59), 2.5, c)
    return finish(im, (64, 64))

def wall():
    im, d = canvas(64, 64)
    g = (214, 214, 222, 255)
    for box in [(3, 6, 31, 20), (33, 6, 61, 20), (3, 24, 19, 38), (21, 24, 45, 38), (47, 24, 61, 38), (3, 42, 31, 56), (33, 42, 61, 56)]: rrect(d, box, 3, g)
    line(d, (-2, 31), (50, 31), 9, CUT)                              # gap around the bullet
    line(d, (0, 31), (47, 31), 4, (255, 142, 52, 255))
    d.polygon(pts([(62, 31), (48, 25), (48, 37)]), fill=(255, 142, 52, 255))
    return finish(im, (64, 64))

ICONS = {"knife": knife(), "gun": gun(), "skull": skull(), "thrown": thrown(), "air": air(), "wall": wall()}
out = []
for name, im in ICONS.items():
    b = io.BytesIO(); im.save(b, "PNG", optimize=True)
    out.append(f'\t{name} = "{base64.b64encode(b.getvalue()).decode()}",')
print("Killfeed.ICON_DATA = {\n" + "\n".join(out) + "\n}")
if len(sys.argv) > 1:
    sheet = Image.new("RGB", (270 * 2 + 64 * 4 + 50, 100 * 1), (36, 38, 46))
    x = 8
    for name, im in ICONS.items():
        sheet.paste(im, (x, 4 if im.height == 90 else 20), im); x += im.width + 8
    sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.LANCZOS); sheet.save(sys.argv[1])
