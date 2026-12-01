"""Lists the separate sprites on a sheet (connected opaque regions, with a
small merge gap) and writes an annotated preview with an id per sprite.

    python tools/ui/find_sprites.py <sheet.png> <preview.png> [gap] [scale]
"""
import sys, json
import numpy as np
from PIL import Image, ImageDraw
from collections import deque


BG = (48, 56, 67)          # opaque backdrop behind some blocks of the sheets


def boxes(path, gap=0):
    """Bounding boxes of 8-connected opaque regions (pixels within `gap` join)."""
    a = np.array(Image.open(path).convert("RGBA"))
    m = (a[..., 3] > 0) & ~np.all(a[..., :3] == BG, axis=-1)
    h, w = m.shape
    seen = np.zeros_like(m)
    out = []
    r = gap + 1
    for y0, x0 in zip(*np.where(m)):
        if seen[y0, x0]:
            continue
        q = deque([(y0, x0)])
        seen[y0, x0] = True
        xs0 = xs1 = x0
        ys0 = ys1 = y0
        n = 0
        while q:
            y, x = q.popleft()
            n += 1
            xs0, xs1, ys0, ys1 = min(xs0, x), max(xs1, x), min(ys0, y), max(ys1, y)
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and m[yy, xx] and not seen[yy, xx]:
                        seen[yy, xx] = True
                        q.append((yy, xx))
        if n >= 4:
            out.append((int(xs0), int(ys0), int(xs1 + 1), int(ys1 + 1)))
    out.sort(key=lambda b: (b[1] // 8, b[0]))
    return out


if __name__ == "__main__":
    src, prev = sys.argv[1], sys.argv[2]
    gap = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    k = int(sys.argv[4]) if len(sys.argv) > 4 else 2
    bs = boxes(src, gap)
    im = Image.open(src).convert("RGBA")
    bg = Image.new("RGBA", im.size, (60, 60, 70, 255))
    bg.alpha_composite(im)
    bg = bg.resize((im.width * k, im.height * k), Image.NEAREST)
    d = ImageDraw.Draw(bg)
    for i, (x0, y0, x1, y1) in enumerate(bs):
        d.rectangle([x0 * k, y0 * k, x1 * k - 1, y1 * k - 1], outline=(255, 0, 255))
        d.text((x0 * k + 1, y0 * k), str(i), fill=(0, 255, 0))
    bg.save(prev)
    json.dump(bs, open(prev[:-4] + ".json", "w"))
    print(len(bs), "sprites")
