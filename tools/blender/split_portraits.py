# Splits a 2x2 expression sheet (transparent background) into separate
# portraits on one shared canvas, bottom-centred, so switching expressions
# never makes the character jump. Also makes graded variants of backgrounds.
#
#   blender -b --disable-autoexec --python tools/blender/split_portraits.py -- sheet <src.png> <out_dir> <name0> <name1> <name2> <name3>
#       names are in reading order: top-left, top-right, bottom-left, bottom-right
#       ("portrait" for the default expression -> portrait.png, others -> portrait_<name>.png)
#   blender -b --disable-autoexec --python tools/blender/split_portraits.py -- evening <src.png> <out.png>
import sys
import numpy as np
import bpy

args = sys.argv[sys.argv.index("--") + 1:]


def load(path):
    im = bpy.data.images.load(path)
    w, h = im.size
    a = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, im.channels)
    if im.channels == 3:
        a = np.concatenate([a, np.ones((h, w, 1), np.float32)], axis=2)
    return a[::-1].copy()          # row 0 = top


def save(a, path):
    h, w = a.shape[:2]
    im = bpy.data.images.new("out", w, h, alpha=True)
    im.pixels[:] = a[::-1].ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    print("wrote", path, w, h)


def gap(profile, lo, hi):
    """Index of the emptiest line between lo and hi (fractions)."""
    n = len(profile)
    a, b = int(n * lo), int(n * hi)
    return a + int(np.argmin(profile[a:b]))


def bbox(alpha):
    ys, xs = np.nonzero(alpha > 0.02)
    return ys.min(), ys.max() + 1, xs.min(), xs.max() + 1


def grow(seed, mask):
    """Flood fill (8-connected) from seed inside mask."""
    cur = seed & mask
    while True:
        p = np.pad(cur, 1)
        nxt = p[1:-1, 1:-1].copy()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                nxt |= p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx]
        nxt &= mask
        if (nxt == cur).all():
            return cur
        cur = nxt


def clean(c):
    """Drop slivers of neighbouring cells: pieces that touch the cell edge
    but are not connected to the character itself."""
    m = c[..., 3] > 0.02
    h, w = m.shape
    seed = np.zeros_like(m)
    seed[h // 3:h * 2 // 3, w // 3:w * 2 // 3] = True
    # Connect through solid pixels only, so faint halos don't join slivers.
    main = grow(seed, c[..., 3] > 0.35)
    for _ in range(3):
        p = np.pad(main, 1)
        main = main | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
    edge = np.zeros_like(m)
    edge[0, :] = edge[-1, :] = edge[:, 0] = edge[:, -1] = True
    stray = grow(edge, m & ~main)
    # Loose bits outside the character's own box are leftovers too.
    t, b, l, r = bbox(main.astype(np.float32))
    inside = np.zeros_like(m)
    inside[max(t - 4, 0):b + 4, max(l - 4, 0):r + 4] = True
    stray |= grow(m & ~main & ~inside, m & ~main)
    c = c.copy()
    c[stray] = 0
    return c


def sheet(src, out_dir, names):
    a = load(src)
    al = a[..., 3]
    row = gap(al.sum(axis=1), 0.4, 0.6)
    cells = []
    for y0, y1 in ((0, row), (row, a.shape[0])):
        col = gap(al[y0:y1].sum(axis=0), 0.4, 0.6)
        for x0, x1 in ((0, col), (col, a.shape[1])):
            c = clean(a[y0:y1, x0:x1])
            t, b, l, r = bbox(c[..., 3])
            cells.append(c[t:b, l:r])
    H = max(c.shape[0] for c in cells)
    W = max(c.shape[1] for c in cells)
    for c, name in zip(cells, names):
        canvas = np.zeros((H, W, 4), np.float32)
        h, w = c.shape[:2]
        x = (W - w) // 2
        canvas[H - h:, x:x + w] = c
        fn = "portrait.png" if name == "portrait" else "portrait_%s.png" % name
        save(canvas, out_dir.rstrip("/\\") + "/" + fn)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def evening(src, out):
    a = load(src)
    rgb = a[..., :3]
    h, w = rgb.shape[:2]
    lum = rgb @ np.array([0.299, 0.587, 0.114], np.float32)
    warmth = np.clip(rgb[..., 0] - rgb[..., 2], 0, 1)
    # Lamps and lit windows: bright and warm -> keep them glowing.
    lamp = smooth(0.55, 0.85, lum) * smooth(0.05, 0.25, warmth)
    # Dusk grade: cool violet shadows, everything dimmer.
    g = rgb * np.array([0.5, 0.46, 0.62], np.float32)
    # Sky glow from the top: pink-orange sunset over bright areas.
    yy = np.linspace(1, 0, h, dtype=np.float32)[:, None]
    sky = smooth(0.35, 1.0, yy) * smooth(0.45, 0.9, lum)
    g = g + sky[..., None] * np.array([0.42, 0.2, 0.1], np.float32)
    # Warm bounce near the lamps.
    g = g * (1 - lamp[..., None]) + (rgb * np.array([1.15, 0.95, 0.6], np.float32)) * lamp[..., None]
    out_a = a.copy()
    out_a[..., :3] = np.clip(g, 0, 1)
    out_a[..., 3] = 1
    save(out_a, out)


if args[0] == "sheet":
    sheet(args[1], args[2], args[3:7])
elif args[0] == "evening":
    evening(args[1], args[2])
