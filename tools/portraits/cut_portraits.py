"""Cuts painted bust portraits off a soft studio backdrop and aligns them on one
shared canvas, so switching expression never makes the character jump.

    python -I tools/portraits/cut_portraits.py <src_dir> <char_id> [--ref smile.png] [--body Base.jpg] [--size 1024]

* Trims screenshot borders / toolbar strips (dark bands along the edges).
* Models the backdrop as a smooth gradient fitted to the image border, then
  removes only backdrop-coloured pixels CONNECTED to the border, so eye whites
  and pale skin inside the figure stay. Edges get a soft alpha and the backdrop
  colour is taken back out of them (no grey fringe).
* Aligns every image to the reference by the figure's silhouette (top of head,
  centre, width), crops all of them to the union of their figures, scales to
  --size px tall and writes assets/portraits/<char_id>/:
      body.png          from --body (the neutral one)
      face_<name>.png   every other image, name cleaned up (lowercase, underscores)
"""
import sys, os, re, glob
import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
import json
# File names as artists tend to write them -> standard expression codes (data/expressions.json).
FIX_NAMES = {"exited": "excited", "embarased_blush": "embarrassed", "embarrassed_blush": "embarrassed",
             "suprissed_sad": "surprised", "surprised_sad": "surprised", "joyaftersadness": "teary_joy",
             "joy_after_sadness": "teary_joy", "deadshock": "shocked", "dead_shock": "shocked",
             "shy_blush_mad": "flustered", "base": "neutral"}


def expression_code(stem):
    doc = json.load(open(os.path.join(ROOT, "data", "expressions.json"), encoding="utf-8"))
    code = FIX_NAMES.get(stem, stem)
    code = doc.get("aliases", {}).get(code, code)
    if code not in doc.get("codes", {}):
        print("  WARNING: '%s' is not a standard expression code - add it to data/expressions.json" % code)
    return code


def trim_dark_bands(a, thresh=150.0, extra=10):
    lum = a[..., :3].mean(2)
    h, w = lum.shape

    def run(v):
        k = 0
        while k < len(v) and v[k] < thresh:
            k += 1
        return k + (extra if k else 0)
    t, b = run(lum.mean(1)), run(lum.mean(1)[::-1])
    l, r = run(lum.mean(0)), run(lum.mean(0)[::-1])
    return a[t:h - b, l:w - r]


def fit_backdrop(a, ring=8):
    """Quadratic gradient per channel, fitted to the outer ring of pixels."""
    h, w = a.shape[:2]
    m = np.zeros((h, w), bool)
    m[:ring], m[-ring:], m[:, :ring], m[:, -ring:] = True, True, True, True
    ys, xs = np.nonzero(m)
    X = xs / w
    Y = ys / h
    A = np.stack([np.ones_like(X), X, Y, X * X, Y * Y, X * Y], 1)
    vals = a[ys, xs, :3]
    # robust: drop ring pixels far from the median (hair touching the border)
    med = np.median(vals, 0)
    keep = np.linalg.norm(vals - med, axis=1) < 40
    coef, *_ = np.linalg.lstsq(A[keep], vals[keep], rcond=None)
    gy, gx = np.mgrid[0:h, 0:w]
    gX, gY = gx / w, gy / h
    B = np.stack([np.ones_like(gX), gX, gY, gX * gX, gY * gY, gX * gY], -1)
    return B @ coef


def border_connected(cand):
    """Pixels of cand connected (4-way) to the image border."""
    seed = np.zeros_like(cand)
    seed[0], seed[-1], seed[:, 0], seed[:, -1] = cand[0], cand[-1], cand[:, 0], cand[:, -1]
    while True:
        grown = seed.copy()
        grown[1:] |= seed[:-1]
        grown[:-1] |= seed[1:]
        grown[:, 1:] |= seed[:, :-1]
        grown[:, :-1] |= seed[:, 1:]
        grown &= cand
        if (grown == seed).all():
            return seed
        seed = grown


def components(mask):
    """4-way connected components: (labels array, sizes list). Labels start at 1."""
    h, w = mask.shape
    lab = np.zeros((h, w), np.int32)
    sizes = [0]
    flat = mask.ravel()
    lflat = lab.ravel()
    cur = 0
    for start in np.flatnonzero(flat):
        if lflat[start]:
            continue
        cur += 1
        stack = [start]
        lflat[start] = cur
        n = 0
        while stack:
            i = stack.pop()
            n += 1
            y, x = divmod(i, w)
            for j in (i - w if y > 0 else -1, i + w if y < h - 1 else -1, i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1):
                if j >= 0 and flat[j] and not lflat[j]:
                    lflat[j] = cur
                    stack.append(j)
        sizes.append(n)
    return lab, sizes


def cut(path, t_lo=9.0, t_hi=30.0):
    a = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    a = trim_dark_bands(a)
    bg = fit_backdrop(a)
    dist = np.linalg.norm(a - bg, axis=2)
    # connectivity on a small copy (fast), then back to full size
    h, w = dist.shape
    k = max(1, int(round(max(h, w) / 512)))
    small = dist[: h // k * k, : w // k * k].reshape(h // k, k, w // k, k).max(axis=(1, 3))
    cand = small < t_hi
    reach = border_connected(cand)
    # Backdrop pockets trapped between hair and neck: enclosed patches of (shadowed)
    # backdrop colour, low in the frame and off to the sides - never mid-face, so a
    # pale face or the eye whites are never cut.
    sh, sw = small.shape
    pocket = small < t_hi * 1.6
    lab, sizes = components(pocket & ~reach)
    yy, xx = np.mgrid[0:sh, 0:sw]
    for i, n in enumerate(sizes):
        if i == 0 or n < cand.size * 0.0008:
            continue
        m = lab == i
        cy, cx = yy[m].mean() / sh, xx[m].mean() / sw
        if cy > 0.45 and abs(cx - 0.5) > 0.15:
            reach |= m
    # small slivers of backdrop between hair strands (outside the face region)
    lab3, sizes3 = components(cand & ~reach)
    for i, n in enumerate(sizes3):
        if i == 0 or n < 3:
            continue
        m = lab3 == i
        cy, cx = yy[m].mean() / sh, xx[m].mean() / sw
        if ((cx - 0.5) / 0.16) ** 2 + ((cy - 0.47) / 0.24) ** 2 > 1.0:
            reach |= m
    # stray specks / smudges in the backdrop: keep only the main figure
    lab2, sizes2 = components(~reach)
    if len(sizes2) > 2:
        main = int(np.argmax(sizes2[1:])) + 1
        reach |= (lab2 != main) & (lab2 > 0)
    reach = np.repeat(np.repeat(reach, k, 0), k, 1)
    full = np.zeros((h, w), bool)
    full[: reach.shape[0], : reach.shape[1]] = reach
    # grow the reachable backdrop one coarse cell so edges are refined at full res
    g = full.copy()
    for _ in range(k):
        g[1:] |= full[:-1]; g[:-1] |= full[1:]; g[:, 1:] |= full[:, :-1]; g[:, :-1] |= full[:, 1:]
        full = g.copy()
    # Full-resolution pass: thin slivers of backdrop between hair strands are lost in
    # the coarse grid; grow the backdrop into every backdrop-coloured pixel it touches.
    cand_f = dist < t_hi * 1.25
    for _ in range(800):
        g = full.copy()
        g[1:] |= full[:-1]; g[:-1] |= full[1:]; g[:, 1:] |= full[:, :-1]; g[:, :-1] |= full[:, 1:]
        g &= cand_f | full
        if (g == full).all():
            break
        full = g
    alpha = np.ones((h, w), np.float32)
    soft = np.clip((dist - t_lo) / (t_hi - t_lo), 0.0, 1.0)
    # soft edges only right next to the figure; haze further out is cleared
    near = ~full
    for _ in range(max(3, k)):
        g = near.copy()
        g[1:] |= near[:-1]; g[:-1] |= near[1:]; g[:, 1:] |= near[:, :-1]; g[:, :-1] |= near[:, 1:]
        near = g
    soft = np.where(near, soft, 0.0)
    alpha[full] = soft[full]
    # take the backdrop colour out of semi-transparent edge pixels
    ae = np.clip(alpha, 1e-3, 1.0)[..., None]
    rgb = np.clip((a - (1.0 - ae) * bg) / ae, 0, 255)
    rgb = np.where(alpha[..., None] > 0.98, a, rgb)
    rgb = np.where(alpha[..., None] < 0.01, a, rgb)    # keep the real colour in case a later pass restores it
    out = np.dstack([rgb, alpha * 255]).astype(np.uint8)
    return out


def silhouette(img):
    m = img[..., 3] > 128
    ys, xs = np.nonzero(m)
    top = ys.min()
    # width of the figure in the upper third (hair), robust to shoulders at the bottom
    band = m[top: top + int((m.shape[0] - top) * 0.45)]
    cols = np.nonzero(band.any(0))[0]
    return top, (cols.min() + cols.max()) / 2.0, cols.max() - cols.min()


def clear_grey_rim(rgba, keep, y_limit, reach=12):
    """Pale, colourless pixels near the outer edge are leftover backdrop (hair is
    saturated, line art dark, skin warm): make them transparent. The face/neck
    area (keep) and the shoulders below y_limit are left alone."""
    a = np.asarray(rgba).astype(np.float32)
    rgb, al = a[..., :3], a[..., 3]
    mx, mn = rgb.max(2), rgb.min(2)
    sat = (mx - mn) / np.maximum(mx, 1.0)
    lum = rgb.mean(2)
    grey = (sat < 0.14) & (lum > 135)
    out = al < 128
    near = out.copy()
    for _ in range(reach):
        g = near.copy()
        g[1:] |= near[:-1]; g[:-1] |= near[1:]; g[:, 1:] |= near[:, :-1]; g[:, :-1] |= near[:, 1:]
        near = g
    rows = np.arange(al.shape[0])[:, None] < y_limit
    # light bluish pixels are never hair (red), skin (warm) or line art (dark)
    bluish = (rgb[..., 2] > rgb[..., 0] + 6) & (lum > 110) & (sat < 0.3) & ~keep & rows
    # ...but only small patches (slivers between strands); a large bluish area is
    # real skin (the "shocked" face is bluish white)
    lab, sizes = components(bluish)
    small = np.array(sizes) < 600
    small[0] = False
    # ...that touch hair (reddish, saturated): slivers sit between strands, specks
    # of pale skin don't
    hair = (rgb[..., 0] > rgb[..., 2] + 25) & (sat > 0.25)
    for _ in range(2):
        g = hair.copy()
        g[1:] |= hair[:-1]; g[:-1] |= hair[1:]; g[:, 1:] |= hair[:, :-1]; g[:, :-1] |= hair[:, 1:]
        hair = g
    touching = np.zeros_like(small)
    touching[np.unique(lab[hair & (lab > 0)])] = True
    bluish = (small & touching)[lab]
    kill = ((grey & near) | bluish) & ~keep & rows
    # a second pass catches pale specks that only touch the edge through other pale pixels
    for _ in range(3):
        g = kill.copy()
        g[1:] |= kill[:-1]; g[:-1] |= kill[1:]; g[:, 1:] |= kill[:, :-1]; g[:, :-1] |= kill[:, 1:]
        kill = g & (grey | bluish) & ~keep & rows
    al = np.where(kill, 0.0, al)
    # soften what is left next to the cleared pixels so edges stay anti-aliased
    out = np.dstack([rgb, al]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def _mask_small(img, scale):
    m = Image.fromarray(img[..., 3]).resize((max(1, round(img.shape[1] * scale)), max(1, round(img.shape[0] * scale))), Image.BILINEAR)
    a = np.asarray(m, np.float32) / 255.0
    # edges carry the shape: use the silhouette's gradient so the bottom crop doesn't dominate
    gy, gx = np.gradient(a)
    return np.hypot(gx, gy)


def register(ref, img, work=256, scales=None):
    """Scale and offset (in ref pixels) that best overlay img's silhouette on ref's."""
    k = work / max(ref.shape[:2])
    R = _mask_small(ref, k)
    H, W = R.shape[0] * 2, R.shape[1] * 2
    FR = np.fft.rfft2(R, (H, W))
    best = (-1.0, 1.0, 0, 0)
    for s in (np.arange(0.6, 2.6, 0.01) if scales is None else scales):
        I = _mask_small(img, k * s)
        if I.shape[0] > H // 2 + R.shape[0] or I.shape[1] > W // 2 + R.shape[1]:
            continue
        FI = np.fft.rfft2(I, (H, W))
        corr = np.fft.irfft2(FR * np.conj(FI), (H, W))
        idx = np.unravel_index(np.argmax(corr), corr.shape)
        score = corr[idx] / (np.sqrt((I * I).sum() * (R * R).sum()) + 1e-9)
        if score > best[0]:
            dy = idx[0] if idx[0] < H // 2 else idx[0] - H
            dx = idx[1] if idx[1] < W // 2 else idx[1] - W
            best = (score, s, dx, dy)
    sc, s, dx, dy = best
    # refine the offset at full resolution scale
    return float(s * 1.0), dx / k, dy / k


def main():
    args = sys.argv[1:]
    src, cid = args[0], args[1]
    opt = {k: v for k, v in zip(args[2::2], args[3::2])}
    ref_name = opt.get("--ref", "smile.png")
    body_name = opt.get("--body", "Base.jpg")
    out_h = int(opt.get("--size", "1024"))
    files = sorted(f for f in glob.glob(os.path.join(src, "*")) if f.lower().endswith((".png", ".jpg", ".jpeg")))
    cuts = {os.path.basename(f): cut(f) for f in files}
    for n, c in cuts.items():
        print("cut", n, c.shape)
    rh, rwid = cuts[ref_name].shape[:2]
    placed = {}
    for n, c in cuts.items():
        s, dx, dy = register(cuts[ref_name], c)
        # fine pass: 4x the resolution around the coarse scale, so offsets are pixel exact
        s, dx, dy = register(cuts[ref_name], c, 1024, np.arange(s - 0.012, s + 0.0121, 0.003))
        # colour and alpha travel separately: RGBA resampling would drop the colour
        # of transparent pixels, which the interior fill below brings back
        size = (max(1, round(c.shape[1] * s)), max(1, round(c.shape[0] * s)))
        at = (int(round(dx)), int(round(dy)))
        col = Image.new("RGB", (rwid, rh), (0, 0, 0))
        col.paste(Image.fromarray(np.ascontiguousarray(c[..., :3])).resize(size, Image.LANCZOS), at)
        alp = Image.new("L", (rwid, rh), 0)
        alp.paste(Image.fromarray(np.ascontiguousarray(c[..., 3])).resize(size, Image.LANCZOS), at)
        placed[n] = (col, alp, (at[0], at[1], at[0] + size[0] - 3, at[1] + size[1] - 3))
        print("align", n, "scale %.3f  offset %d,%d" % (s, dx, dy))
    # Every expression shares the silhouette, so anything well inside the reference
    # figure is solid in all of them (a pale face can match the backdrop colour).
    from PIL import ImageFilter
    inner = placed[ref_name][1].point(lambda v: 255 if v > 200 else 0)
    for _ in range(max(1, rh // 300)):
        inner = inner.filter(ImageFilter.MinFilter(9))
    # ...but only over the face: an oval around its middle. Gaps in the hair and the
    # pockets beside the neck stay see-through.
    ia = np.asarray(inner) > 0
    ys, xs = np.nonzero(ia)
    cy0, cy1 = ys.min(), ys.max()
    fx = (xs.min() + xs.max()) / 2.0
    fh, fw = cy1 - cy0, xs.max() - xs.min()
    fy = cy0 + fh * 0.42
    gy, gx = np.mgrid[0:ia.shape[0], 0:ia.shape[1]]
    oval = ((gx - fx) / (fw * 0.29)) ** 2 + ((gy - fy) / (fh * 0.30)) ** 2 <= 1.0
    oval |= (np.abs(gx - fx) < fw * 0.12) & (gy > cy0 + fh * 0.55)     # neck and chest
    inner = Image.fromarray(((ia & oval) * 255).astype(np.uint8))
    for n, (col, alp, bounds) in list(placed.items()):
        own = np.zeros((rh, rwid), np.uint8)     # only where this image has real pixels
        bx0, by0, bx1, by1 = max(0, bounds[0]), max(0, bounds[1]), min(rwid, bounds[2]), min(rh, bounds[3])
        own[by0:by1, bx0:bx1] = 255
        alp = Image.fromarray(np.maximum(np.asarray(alp), np.minimum(np.asarray(inner), own)))
        rgba = col.copy()
        rgba.putalpha(alp)
        placed[n] = clear_grey_rim(rgba, ia & oval, cy0 + fh * 0.86)
    # shared crop: union of all figures (+ a margin), bottom kept at the image bottom
    boxes = [p.getchannel("A").point(lambda v: 255 if v > 20 else 0).getbbox() for p in placed.values()]
    x0 = min(b[0] for b in boxes); y0 = min(b[1] for b in boxes)
    x1 = max(b[2] for b in boxes); y1 = max(b[3] for b in boxes)
    pad = int((y1 - y0) * 0.03)
    box = (max(0, x0 - pad), max(0, y0 - pad), min(rwid, x1 + pad), y1)
    out_dir = os.path.join(ROOT, "assets", "portraits", cid)
    os.makedirs(out_dir, exist_ok=True)
    for n, p in placed.items():
        q = p.crop(box)
        q = q.resize((round(q.width * out_h / q.height), out_h), Image.LANCZOS)
        stem = re.sub(r"[^a-z0-9]+", "_", os.path.splitext(n)[0].lower()).strip("_")
        code = expression_code(stem)
        name = "body.png" if n == body_name or code == "neutral" else f"face_{code}.png"
        q.save(os.path.join(out_dir, name), optimize=True)
        print("wrote", name, q.size)


if __name__ == "__main__":
    main()
