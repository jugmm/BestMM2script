"""Pulls the block textures the map-texture feature uses out of a Minecraft assets zip and writes
them as 16x16 PNGs, then prints the palette (name -> average colour) as a Luau table.
Usage: python tools/make_minecraft_textures.py path/to/assets.zip textures/minecraft"""
import io, os, sys, zipfile
from PIL import Image

NAMES = """stone cobblestone stone_bricks dirt grass_block_top sand gravel oak_planks spruce_planks bricks sandstone
snow ice obsidian netherrack iron_block gold_block diamond_block oak_leaves
granite quartz_block_side deepslate diorite packed_ice mud""".split()
COLOURS = "white orange magenta light_blue yellow lime pink gray light_gray cyan purple blue brown green red black".split()
NAMES += [c + "_wool" for c in COLOURS]
TINT = {"grass_block_top": (145, 189, 89), "oak_leaves": (72, 181, 24)}  # the game colours these per biome; baked in here

zin = zipfile.ZipFile(sys.argv[1]); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
rows = []
for name in NAMES:
    im = Image.open(io.BytesIO(zin.read(f"assets/minecraft/textures/block/{name}.png"))).convert("RGBA")
    if name in TINT:
        r, g, b = TINT[name]
        px = im.load()
        for y in range(im.height):
            for x in range(im.width):
                p = px[x, y]; px[x, y] = (p[0] * r // 255, p[1] * g // 255, p[2] * b // 255, p[3])
    im = im.crop((0, 0, 16, 16))  # animated strips: first frame
    im.save(f"{out}/{name}.png", optimize=True)
    px = list(im.getdata()); a = [p for p in px if p[3] > 0]  # noqa
    rows.append((name, *[round(sum(p[i] for p in a) / len(a)) for i in range(3)]))
print("MC.PALETTE = {\n" + "\n".join(f'\t{{ "{n}", {r}, {g}, {b} }},' for n, r, g, b in rows) + "\n}")
