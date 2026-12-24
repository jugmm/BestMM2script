"""Draws the Minecraft sky: six skybox faces for day and night plus the sun and moon textures.
Usage: python tools/make_minecraft_sky.py path/to/assets.zip textures/minecraft/sky
The sky is a vertical gradient (Minecraft's sky and fog colours) with its blocky clouds on the up face only, so
nothing has to line up across face edges. Sun and moon are the game's own textures, set on the Sky object."""
import io, math, os, sys, zipfile
from PIL import Image

N = 256
zin = zipfile.ZipFile(sys.argv[1]); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
tex = lambda p: Image.open(io.BytesIO(zin.read("assets/minecraft/textures/environment/" + p)))
clouds = tex("clouds.png").convert("L")
cp = clouds.load(); cw, ch = clouds.size
if sum(1 for y in range(ch) for x in range(cw) if cp[x, y] > 127) > cw * ch * 0.6:   # make sure white = cloud
    clouds = clouds.point(lambda v: 255 - v); cp = clouds.load()

def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a))); return t * t * (3 - 2 * t)

SKY = {
    "day":   dict(zenith=(120, 167, 255), horizon=(192, 216, 255), cloud=(255, 255, 255), cloud_alpha=0.88),
    "night": dict(zenith=(5, 8, 24),      horizon=(18, 24, 52),    cloud=(44, 50, 84),    cloud_alpha=0.55),
}

def face(kind, side):
    s = SKY[kind]; im = Image.new("RGB", (N, N)); px = im.load()
    for j in range(N):
        for i in range(N):
            a = 2 * (i + .5) / N - 1; b = 1 - 2 * (j + .5) / N
            if side == "up": d = (a, 1.0, b)
            elif side == "dn": d = (a, -1.0, b)
            else: d = (a, b, 1.0)
            dy = d[1] / math.sqrt(d[0] ** 2 + d[1] ** 2 + d[2] ** 2)
            t = smooth(0.0, 0.85, dy) if dy > 0 else 0.0            # horizon haze up to the zenith colour
            col = [s["horizon"][k] + (s["zenith"][k] - s["horizon"][k]) * t for k in range(3)]
            if side == "up":
                u, v = d[0] / d[1] * 14, d[2] / d[1] * 14           # ~14 cloud texels per unit: blocky, ~9px each
                if cp[int(u) % cw, int(v) % ch] > 127:
                    m = smooth(0.72, 0.9, dy) * s["cloud_alpha"]    # fades out before the face edge
                    col = [col[k] + (s["cloud"][k] - col[k]) * m for k in range(3)]
            px[i, j] = tuple(int(c) for c in col)
    return im

for kind in SKY:
    for side, name in (("bk", "side"), ("ft", "side"), ("lf", "side"), ("rt", "side"), ("dn", "dn"), ("up", "up")):
        key = (kind, name)
        if key not in face.__dict__.setdefault("cache", {}): face.cache[key] = face(kind, "up" if name == "up" else "dn" if name == "dn" else "side")
        face.cache[key].save(f"{out}/{kind}_{side}.png", optimize=True)

for src, name in (("celestial/sun.png", "sun"), ("celestial/moon/full_moon.png", "moon")):
    im = tex(src).convert("RGBA"); im.resize((128, 128), Image.NEAREST).save(f"{out}/{name}.png", optimize=True)
print("ok", sorted(os.listdir(out)))
