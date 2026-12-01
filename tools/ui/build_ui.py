"""Cuts the pixel-art UI kit out of the source sheets in art_src/ui/ into
assets/ui/*.png (scaled up with nearest-neighbour) and writes
data/ui_kit.json, the manifest the game's theme reads (9-slice margins are
already multiplied by the scale).

    python tools/ui/build_ui.py [preview.png]

Pieces are picked by a POINT inside the sprite (the script finds the sprite's
bounding box), or by an explicit box [x0, y0, x1, y1] for sheets on a grid.
"""
import os, sys, json
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
from find_sprites import boxes, BG

SRC = os.path.join(ROOT, "art_src", "ui")
OUT = os.path.join(ROOT, "assets", "ui")
BOOKS, COINS, TIME = "UI books & more.png", "coins_sprites.png", "Time & weather.png"
S = 2                                   # one source pixel = 2 screen pixels

# name: (sheet, point or box, 9-slice margins in source px (l, t, r, b) or None)
PIECES = {
    # panels
    "panel_page": (BOOKS, (680, 112), (6, 6, 6, 6)),
    "panel_parchment": (BOOKS, [608, 16, 656, 80], (7, 7, 7, 7)),
    "panel_frame": (BOOKS, (632, 112), (8, 8, 8, 8)),
    "panel_card": (BOOKS, (792, 88), (5, 5, 5, 5)),
    "panel_dark": (BOOKS, (743, 88), (5, 5, 5, 5)),
    "frame_gold": (BOOKS, (743, 40), (11, 11, 11, 11)),
    "frame_gold_light": (BOOKS, (792, 40), (11, 11, 11, 11)),
    # buttons (plain ribbons)
    "btn_cream": (BOOKS, (32, 280), (4, 4, 4, 4)),
    "btn_yellow": (BOOKS, (368, 280), (4, 4, 4, 4)),
    "btn_orange": (BOOKS, (176, 280), (4, 4, 4, 4)),
    "btn_navy": (BOOKS, (240, 280), (4, 4, 4, 4)),
    "btn_brown": (BOOKS, (96, 280), (4, 4, 4, 4)),
    "btn_green": (BOOKS, (304, 280), (4, 4, 4, 4)),
    # title banners (hexagon ends) and tags (notched ends)
    "banner_navy": (BOOKS, (240, 312), (8, 4, 8, 4)),
    "banner_cream": (BOOKS, (32, 312), (8, 4, 8, 4)),
    "banner_orange": (BOOKS, (176, 312), (8, 4, 8, 4)),
    "banner_yellow": (BOOKS, (368, 312), (8, 4, 8, 4)),
    "tag_cream": (BOOKS, (32, 328), (8, 4, 8, 4)),
    "tag_yellow": (BOOKS, (368, 328), (8, 4, 8, 4)),
    "tag_navy": (BOOKS, (240, 328), (8, 4, 8, 4)),
    "pill_cream": (BOOKS, (32, 344), (6, 4, 6, 4)),
    "pill_navy": (BOOKS, (240, 344), (6, 4, 6, 4)),
    # icons (normal / hover pairs from the books sheet)
    "icon_quest": (BOOKS, [592, 240, 609, 256], None), "icon_quest_hi": (BOOKS, [592, 256, 609, 272], None),
    "icon_bonds": (BOOKS, (664, 248), None), "icon_bonds_hi": (BOOKS, (664, 263), None),
    "icon_lock": (BOOKS, (696, 248), None), "icon_lock_hi": (BOOKS, (696, 263), None),
    "icon_letter": (BOOKS, (568, 248), None), "icon_letter_hi": (BOOKS, (568, 264), None),
    "icon_pin": (BOOKS, (616, 248), None), "icon_pin_hi": (BOOKS, (616, 263), None),
    "icon_star_badge": (BOOKS, (744, 199), None), "icon_star_badge_hi": (BOOKS, (744, 215), None),
    "icon_book": (BOOKS, [464, 192, 481, 208], None), "icon_book_hi": (BOOKS, [464, 208, 481, 224], None),
    "icon_book_blue": (BOOKS, [512, 192, 529, 208], None), "icon_book_blue_hi": (BOOKS, [512, 208, 529, 224], None),
    "icon_journal": (BOOKS, [544, 192, 561, 208], None), "icon_journal_hi": (BOOKS, [544, 208, 561, 224], None),
    "icon_check": (BOOKS, (776, 216), None), "icon_cross": (BOOKS, (792, 216), None),
    "icon_check_hi": (BOOKS, (776, 231), None), "icon_cross_hi": (BOOKS, (792, 231), None),
    # coin sheet
    "coin": (COINS, (24, 25), None),
    "coin_small": (COINS, (39, 27), None),
    "star": (COINS, (24, 200), None), "star_silver": (COINS, (24, 216), None),
    "star_dark": (COINS, (24, 232), None), "star_bronze": (COINS, (24, 248), None),
    "heart": (COINS, (328, 202), None), "heart_shine": (COINS, (344, 202), None),
    "heart_pale": (COINS, (360, 202), None), "heart_gem": (COINS, (376, 202), None),
    "potion_green": (COINS, (664, 257), None), "potion_blue": (COINS, (680, 257), None),
    "potion_red": (COINS, (648, 257), None),
    "bag": (COINS, (520, 488), None), "bag_green": (COINS, (520, 505), None),
    "chest": (COINS, [16, 543, 32, 560], None), "chest_blue": (COINS, [16, 575, 32, 592], None),
    "cursor_arrow": (BOOKS, [582, 386, 591, 399], None), "cursor_arrow2": (BOOKS, [593, 386, 602, 399], None),
    "cursor_hand": (BOOKS, [483, 401, 494, 415], None), "cursor_hand2": (BOOKS, [499, 401, 510, 415], None),
}
# Animated coin spin + shine.
for i, x in enumerate((72, 88, 104, 120, 136, 152)):
    PIECES["coin_spin_%d" % i] = (COINS, (x, 25), None)
for i, x in enumerate((184, 200, 216, 232, 248, 264, 280)):
    PIECES["coin_shine_%d" % i] = (COINS, (x, 25), None)
# Time & weather dials (48 px grid).
G = 48
TIME_DIALS = {
    "dawn": (1, 0), "day": (1, 1), "sunset": (1, 2),
    "evening": (2, 0), "night": (2, 1), "late_night": (2, 2),
}
for nm, (r, c) in TIME_DIALS.items():
    PIECES["dial_" + nm] = (TIME, [16 + G * c, 16 + G * r, 16 + G * (c + 1), 16 + G * (r + 1)], None)
    PIECES["sky_" + nm] = (TIME, [176 + G * c, 16 + G * r, 176 + G * (c + 1), 16 + G * (r + 1)], None)
PIECES["dial_frame"] = (TIME, [16 + G, 16, 16 + 2 * G, 16 + G], None)
for r, w in enumerate(("cloudy", "storm", "rain")):
    for c, t in enumerate(("day", "sunset", "night")):
        PIECES["dial_%s_%s" % (w, t)] = (TIME, [16 + G * c, 176 + G * r, 16 + G * (c + 1), 176 + G * (r + 1)], None)
        PIECES["sky_%s_%s" % (w, t)] = (TIME, [176 + G * c, 176 + G * r, 176 + G * (c + 1), 176 + G * (r + 1)], None)

# The sheet's pointing hand points down; the cursor should point up.
FLIP_V = {"cursor_hand", "cursor_hand2"}

_cache = {}


def sheet(name):
    if name not in _cache:
        p = os.path.join(SRC, name)
        im = Image.open(p).convert("RGBA")
        a = np.array(im)
        bgmask = np.all(a[..., :3] == BG, axis=-1)
        if name == BOOKS:                  # only the ribbon block has an opaque backdrop
            keep = np.ones_like(bgmask)
            keep[250:, :430] = False
            bgmask &= ~keep
        a[bgmask] = 0
        _cache[name] = (Image.fromarray(a), boxes(p, 0))
    return _cache[name]


def find(name, pt):
    im, bs = sheet(name)
    x, y = pt
    hit = [b for b in bs if b[0] <= x < b[2] and b[1] <= y < b[3]]
    if not hit:
        raise KeyError("%s: no sprite at %s" % (name, pt))
    return min(hit, key=lambda b: (b[2] - b[0]) * (b[3] - b[1]))


def main(preview=None):
    os.makedirs(OUT, exist_ok=True)
    manifest = {"_doc": "Generated by tools/ui/build_ui.py from art_src/ui. Paths under assets/; "
                        "margins = 9-slice margins in screen pixels (l, t, r, b).", "scale": S, "pieces": {}}
    tiles = []
    for name, (sh, pick, margins) in PIECES.items():
        im, _ = sheet(sh)
        box = tuple(pick) if len(pick) == 4 else find(sh, pick)
        sprite = im.crop(box)
        if name in FLIP_V:
            sprite = sprite.transpose(Image.FLIP_TOP_BOTTOM)
        bb = sprite.getbbox()
        if bb and len(pick) == 4:
            sprite = sprite.crop(bb)
        big = sprite.resize((sprite.width * S, sprite.height * S), Image.NEAREST)
        rel = "ui/%s.png" % name
        big.save(os.path.join(OUT, name + ".png"))
        e = {"path": rel, "size": [big.width, big.height]}
        if margins:
            e["margins"] = [m * S for m in margins]
        manifest["pieces"][name] = e
        tiles.append((name, big))
    json.dump(manifest, open(os.path.join(ROOT, "data", "ui_kit.json"), "w"), indent=1)
    print(len(tiles), "pieces")
    if preview:
        cols, cw, ch = 8, 150, 120
        rows = (len(tiles) + cols - 1) // cols
        pv = Image.new("RGBA", (cols * cw, rows * ch), (70, 74, 86, 255))
        d = ImageDraw.Draw(pv)
        for i, (n, t) in enumerate(tiles):
            x, y = (i % cols) * cw, (i // cols) * ch
            t2 = t.copy()
            t2.thumbnail((cw - 10, ch - 22), Image.NEAREST)
            pv.alpha_composite(t2, (x + 5, y + 4))
            d.text((x + 4, y + ch - 16), n[:22], fill=(255, 255, 160))
        pv.save(preview)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else None)
