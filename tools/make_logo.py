"""Draws the MM2 Monitor logo as pixel art: an eye with a crosshair pupil. Writes assets/icon.png, logo.png, icon.svg, logo.svg."""
from pathlib import Path
from PIL import Image, ImageFilter
import math

OUT = Path(__file__).resolve().parents[1] / 'assets'
BG, PANEL, EDGE = (22, 21, 28), (16, 15, 22), (38, 37, 46)
ACCENT, ACCENT_DIM, ACCENT_DARK = (197, 199, 255), (140, 143, 226), (72, 74, 140)
WHITE, GREY = (255, 255, 255), (150, 150, 158)

N = 48  # icon grid


def eye():
    """Pixel -> color for the icon, on an N x N grid."""
    px = {}
    c = (N - 1) / 2
    def half_height(x):
        t = (x - c) / 21
        return 12.5 * max(0.0, 1 - t * t) ** 0.85
    inside = lambda x, y: abs(y - c) <= half_height(x) - 0.2
    for y in range(N):
        for x in range(N):
            if not inside(x, y):
                continue
            edge = not (inside(x - 2, y) and inside(x + 2, y) and inside(x, y - 2) and inside(x, y + 2))
            px[(x, y)] = ACCENT if edge else PANEL
    # iris, with a darker ring
    for y in range(N):
        for x in range(N):
            d = math.hypot(x - c, y - c)
            if (x, y) in px and px[(x, y)] != ACCENT:
                if d <= 9:
                    px[(x, y)] = ACCENT_DARK if d > 7 else ACCENT_DIM
    # pupil
    for y in range(int(c) - 2, int(c) + 3):
        for x in range(int(c) - 2, int(c) + 3):
            px[(x, y)] = WHITE
    # crosshair ticks outside the iris
    for k in range(11, 18):
        for pos in ((int(c), int(c) - k), (int(c), int(c) + k + 1), (int(c) - k, int(c)), (int(c) + k + 1, int(c))):
            if k % 3 != 2:
                px[pos] = ACCENT
    # glint on the iris
    for pos in ((int(c) - 5, int(c) - 5), (int(c) - 4, int(c) - 5), (int(c) - 5, int(c) - 4)):
        px[pos] = WHITE
    return px


GLYPHS = {
    'M': ['X...X', 'XX.XX', 'X.X.X', 'X...X', 'X...X', 'X...X', 'X...X'],
    'O': ['.XXX.', 'X...X', 'X...X', 'X...X', 'X...X', 'X...X', '.XXX.'],
    'N': ['X...X', 'XX..X', 'X.X.X', 'X..XX', 'X...X', 'X...X', 'X...X'],
    'I': ['XXXXX', '..X..', '..X..', '..X..', '..X..', '..X..', 'XXXXX'],
    'T': ['XXXXX', '..X..', '..X..', '..X..', '..X..', '..X..', '..X..'],
    'R': ['XXXX.', 'X...X', 'X...X', 'XXXX.', 'X.X..', 'X..X.', 'X...X'],
    '2': ['.XXX.', 'X...X', '....X', '...X.', '..X..', '.X...', 'XXXXX'],
}


def text(word, gap=1):
    px, x = set(), 0
    for ch in word:
        for y, row in enumerate(GLYPHS[ch]):
            for i, cell in enumerate(row):
                if cell == 'X':
                    px.add((x + i, y))
        x += 5 + gap
    return px, x - gap


def rects(pixels, scale, ox, oy):
    return [(ox + x * scale, oy + y * scale, scale, color) for (x, y), color in pixels.items()]


def compose(icon_only):
    icon = eye()
    if icon_only:
        size, scale, ox, oy = 512, 9, 40, 40
        shapes = rects(icon, scale, ox, oy)
    else:
        size = None
        scale = 8
        shapes = rects(icon, scale, 56, 56)
        big, bw = text('MM2')
        small, sw = text('MONITOR')
        B, S, gap = 16, 8, 28
        top = (56 * 2 + N * scale - (7 * B + gap + 7 * S)) // 2
        left = 56 + N * scale + 56
        shapes += rects({p: ACCENT for p in big}, B, left, top)
        shapes += rects({p: GREY for p in small}, S, left + 4, top + 7 * B + gap)
        width = left + max(bw * B, sw * S + 4) + 64
        size = (width, 56 * 2 + N * scale)
    return size, shapes


def render(name, icon_only):
    size, shapes = compose(icon_only)
    w, h = (size, size) if isinstance(size, int) else size
    pad = 14
    # soft accent glow under the art
    glow = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    base = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    for x, y, s, color in shapes:
        for layer, c in ((glow, ACCENT if color != PANEL else None), (base, color)):
            if c:
                layer.paste(c + (255 if layer is base else 120,), (x, y, x + s, y + s))
    glow = glow.filter(ImageFilter.GaussianBlur(18))
    img = Image.new('RGBA', (w, h), BG + (255,))
    # panel with a thin edge
    img.paste(EDGE + (255,), (pad - 2, pad - 2, w - pad + 2, h - pad + 2))
    img.paste(PANEL + (255,), (pad, pad, w - pad, h - pad))
    img = Image.alpha_composite(img, glow)
    img = Image.alpha_composite(img, base)
    img.save(OUT / (name + '.png'))
    # vector version: same rectangles, no blur
    hexa = lambda c: '#%02x%02x%02x' % c
    rows = ''.join(f'<rect x="{x}" y="{y}" width="{s}" height="{s}" fill="{hexa(c)}"/>' for x, y, s, c in shapes)
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" shape-rendering="crispEdges">'
           f'<rect width="{w}" height="{h}" fill="{hexa(BG)}"/><rect x="{pad-2}" y="{pad-2}" width="{w-2*pad+4}" height="{h-2*pad+4}" fill="{hexa(EDGE)}"/>'
           f'<rect x="{pad}" y="{pad}" width="{w-2*pad}" height="{h-2*pad}" fill="{hexa(PANEL)}"/>{rows}</svg>')
    (OUT / (name + '.svg')).write_text(svg, encoding='utf-8')
    print(name, w, h)


if __name__ == '__main__':
    OUT.mkdir(exist_ok=True)
    render('icon', True)
    render('logo', False)
