"""Draws the weather particle textures and prints them as a Luau table (name -> base64 PNG).
Usage: python tools/make_weather_textures.py [preview.png]
White shapes on transparent; the emitter's Color tints them."""
import base64, io, math, sys
from PIL import Image

N, SS = 64, 4  # canvas size, supersampling

def draw(alpha_fn):
    big = N * SS
    im = Image.new("RGBA", (big, big), (255, 255, 255, 0))
    px = im.load()
    for y in range(big):
        for x in range(big):
            a = alpha_fn((x + .5) / big * 2 - 1, (y + .5) / big * 2 - 1)  # -1..1, y down
            if a > 0:
                px[x, y] = (255, 255, 255, int(255 * min(a, 1)))
    return im.resize((N, N), Image.LANCZOS)

def glow(x, y):
    r = math.hypot(x, y)
    return 0 if r >= 1 else (1 - r) ** 1.6 * 0.9 + (0.45 if r < 0.22 else 0) * (1 - r / 0.22)

def streak(x, y):
    if abs(y) > 0.95: return 0
    t = (y + 1) / 2                      # 0 top, 1 bottom: brighter toward the leading (bottom) end
    return math.exp(-(x / 0.06) ** 2) * math.sin(math.pi * t) ** 0.7 * (0.35 + 0.65 * t)

def leaf(x, y):
    t = (0.9 - y) / 1.8                  # 0 stem (bottom) .. 1 tip (top)
    if not 0 < t < 1: return 0
    half = 0.52 * math.sin(math.pi * t ** 0.85) ** 0.9
    d = abs(x - 0.12 * math.sin(math.pi * t) * 0.6)   # slight bend
    if d >= half: return 0
    edge = min(1, (half - d) / 0.07)
    vein = 0.35 if d < 0.035 and 0.1 < t < 0.9 else 0
    return max(0, edge * 0.95 - vein)

def petal(x, y):
    t = (0.85 - y) / 1.7
    if not 0 < t < 1: return 0
    half = 0.62 * math.sin(math.pi * t ** 0.6) ** 0.8 * (1 - 0.12 * (1 - t))
    d = abs(x)
    if d >= half: return 0
    notch = 0.18 * max(0, (t - 0.88) / 0.12)          # small dent at the tip
    if y < -0.7 and d < notch: return 0
    return min(1, (half - d) / 0.08) * 0.95

TEX = {"dot": glow, "streak": streak, "leaf": leaf, "petal": petal}
imgs = {k: draw(f) for k, f in TEX.items()}
out = []
for k, im in imgs.items():
    b = io.BytesIO(); im.save(b, "PNG", optimize=True)
    out.append(f'\t{k} = "{base64.b64encode(b.getvalue()).decode()}",')
print("Weather.TEXTURES = {\n" + "\n".join(out) + "\n}")
if len(sys.argv) > 1:
    sheet = Image.new("RGB", (N * 4 * 3, N * 3), (40, 40, 60))
    for i, im in enumerate(imgs.values()):
        t = Image.new("RGBA", (N, N), (40, 40, 60, 255)); t.alpha_composite(im)
        sheet.paste(t.convert("RGB").resize((N * 3, N * 3), Image.NEAREST), (i * N * 3, 0))
    sheet.save(sys.argv[1])
