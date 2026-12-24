"""Builds the kill feed's weapon icons: a flat white silhouette of every weapon in the game, from the game's own item pictures.
Usage: python tools/make_weapon_icons.py weapons.json icons/weapons [preview.png]
weapons.json is exported from the game's Sync table: a list of {key, kind, rarity, image}. Each picture is a transparent render with the tip
toward the top left and the handle toward the bottom right; it is rotated so the long axis is horizontal, then mirrored so the tip points right (handle left), and drawn
white at 132x44 (twice the size it is shown at). Every weapon in the table gets its own file, named by its key."""
import io, json, os, sys, time, urllib.request, concurrent.futures
import numpy as np
from PIL import Image, ImageOps

W, H = 132, 44
src = json.load(open(sys.argv[1])); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
want = [x for x in src if x.get("name") != "TestItem"]   # every real weapon gets its own silhouette (a hidden test item shares a key with "Molten" apart from its case)

def thumbs(ids):
    got = {}
    for i in range(0, len(ids), 100):
        batch = ids[i:i + 100]
        for attempt in range(6):
            url = "https://thumbnails.roblox.com/v1/assets?assetIds=" + ",".join(map(str, batch)) + "&size=420x420&format=Png&isCircular=false"
            data = json.load(urllib.request.urlopen(url, timeout=40))["data"]
            pending = [d["targetId"] for d in data if d["state"] == "Pending"]
            for d in data:
                if d["state"] == "Completed": got[d["targetId"]] = d["imageUrl"]
            if not pending: break
            batch = pending; time.sleep(2)
    return got

def silhouette(im):
    a = np.asarray(im.getchannel("A"), dtype=np.float32) / 255
    ys, xs = np.nonzero(a > 0.15)
    if len(xs) < 50: return None
    pts = np.stack([xs, ys], 1).astype(np.float32); c = pts.mean(0)
    vals, vecs = np.linalg.eigh(np.cov((pts - c).T)); u = vecs[:, 1]
    if u[0] + u[1] > 0: u = -u                                  # point the long axis toward the top left, where the tip is
    theta = np.degrees(np.arctan2(u[1], u[0]))                  # PIL rotates counter-clockwise: this turns u into (+-1, 0)
    r = im.rotate(theta, resample=Image.BICUBIC, expand=True, center=(float(c[0]), float(c[1])))
    # level it: the rotation within 30 degrees that gives the smallest bounding box (a revolver's barrel ends up horizontal)
    small = r.getchannel("A").resize((140, 140), Image.BILINEAR)
    def box_area(angle):
        m = np.asarray(small.rotate(angle, resample=Image.BILINEAR, expand=True), dtype=np.float32) > 40
        xs_, ys_ = np.nonzero(m.any(0))[0], np.nonzero(m.any(1))[0]
        return (xs_[-1] - xs_[0] + 1) * (ys_[-1] - ys_[0] + 1) if len(xs_) and len(ys_) else 1e9
    best = min(range(-30, 31, 2), key=box_area)
    if best: r = r.rotate(best, resample=Image.BICUBIC, expand=True)
    ra = np.asarray(r.getchannel("A"), dtype=np.float32)
    xs2 = np.nonzero((ra > 40).any(0))[0]; ys2 = np.nonzero((ra > 40).any(1))[0]
    if len(xs2) == 0: return None
    col = (ra[:, xs2[0]:xs2[-1] + 1] > 40).sum(0)               # thickness along the axis
    n = max(4, len(col) // 7)
    if col[:n].mean() > col[-n:].mean() * 1.25:                 # thick end on the left: it is the handle, so turn it around
        r = ImageOps.mirror(r)   # mirrored, not turned over: turning it 180 degrees would hang a grip upward
        ra = np.asarray(r.getchannel("A"), dtype=np.float32)
        xs2 = np.nonzero((ra > 40).any(0))[0]; ys2 = np.nonzero((ra > 40).any(1))[0]
    r = r.crop((xs2[0], ys2[0], xs2[-1] + 1, ys2[-1] + 1))
    alpha = r.getchannel("A"); scale = min((W - 4) / alpha.width, (H - 4) / alpha.height)
    size = (max(1, round(alpha.width * scale)), max(1, round(alpha.height * scale)))
    alpha = alpha.resize(size, Image.LANCZOS)
    canvas = Image.new("RGBA", (W, H), (255, 255, 255, 0))
    mask = Image.new("RGBA", size, (255, 255, 255, 255)); mask.putalpha(alpha)
    canvas.alpha_composite(mask, ((W - size[0]) // 2, (H - size[1]) // 2))
    return ImageOps.mirror(canvas)   # weapons point right, toward the victim, like the CS:GO feed

todo = [x for x in want if not os.path.exists(f"{out}/{x['key']}.png")]
print(len(want), "wanted,", len(todo), "to make")
urls = thumbs(sorted({x["image"] for x in todo}))
def work(x):
    u = urls.get(x["image"])
    if not u: return x["key"], "no thumbnail"
    try:
        im = Image.open(io.BytesIO(urllib.request.urlopen(u, timeout=40).read())).convert("RGBA")
        s = silhouette(im)
        if s is None: return x["key"], "empty"
        s.save(f"{out}/{x['key']}.png", optimize=True); return x["key"], None
    except Exception as e: return x["key"], str(e)[:60]
failed = []
with concurrent.futures.ThreadPoolExecutor(8) as ex:
    for key, err in ex.map(work, todo):
        if err: failed.append((key, err))
print("done; failed:", failed[:20], len(failed))
total = sum(os.path.getsize(f"{out}/{f}") for f in os.listdir(out))
print(len(os.listdir(out)), "files", total // 1024, "KB")
if len(sys.argv) > 3:
    keys = [x["key"] for x in want if os.path.exists(f"{out}/{x['key']}.png")]
    import random; random.seed(3); pick = random.sample(keys, min(40, len(keys)))
    sheet = Image.new("RGB", (W * 5 + 60, (H + 8) * 8 + 8), (40, 42, 52))
    for i, k in enumerate(pick):
        im = Image.open(f"{out}/{k}.png"); sheet.paste(im, (8 + (i % 5) * (W + 10), 8 + (i // 5) * (H + 8)), im)
    sheet.save(sys.argv[3]); print("sample:", ", ".join(pick[:12]))
