"""Renders UI icons from IsometricSetup.blend (potions / weapons / interior pack).

    blender -b --disable-autoexec <abs>/IsometricSetup.blend --python tools/blender/build_icons.py -- <project_dir>

* Item icons (data/items.json "icon" paths) for every item a model fits,
  recoloured per item (hue windows, tints) with glowing liquids and crystals.
* HUD icons (coins, stamina, magic and the menu buttons): assets/icons/hud_*.png.
* A library of every potion-pack prop and every separate weapon:
  assets/icons/lib/*.png, listed in data/icon_library.json.

Icons are 96 x 96: rendered with the game's isometric camera at 4x, cel
shaded, downsampled with a crisp alpha edge, lightly posterized and given the
1 px ink outline the buildings and props use (shaders/ui_icon.gdshader adds
the hover / magic effects at runtime).
"""
import bpy, sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from mathutils import Vector, Matrix
import pack_split
import iso_render as ir

PROJECT = sys.argv[sys.argv.index("--") + 1]
SIZE = 96
PAD = 5            # px of the final icon left free around the model

st = ir.Stage(sun_energy=3.4)
# Icons read better a little brighter than the world (no CanvasModulate on UI).
RAMP = ((0.62, 0.6, 0.7), (0.86, 0.85, 0.88), (1.08, 1.05, 1.0))
P = dict(pack_split.split("PotionsAndStuf", "P", 0.02))
W = dict(pack_split.split("Weapons", "W", 0.0))
I = dict(pack_split.split("InteriorDecoration", "I", 0.05))
ALL = {**P, **W, **I}

RED, ORANGE, YELLOW, GREEN, CYAN, BLUE, PURPLE = 0.0, 0.07, 0.14, 0.33, 0.5, 0.6, 0.78


def standing(ob):
    """Centre the base of a piece on the origin."""
    mn, mx = pack_split.bounds([ob])
    return Matrix.Translation(-Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z)))


def weapon_pose(ob):
    """Weapons lie flat along Y with the head towards -Y: stand them in the
    camera plane, head to the upper right, blade facing the camera."""
    mn, mx = pack_split.bounds([ob])
    c = (mn + mx) / 2
    d = (st.RIGHT + st.UP).normalized()          # screen up-right
    n = -st.FWD                                   # towards the camera
    y_to = -d                                     # -Y (head) -> d
    x_to = y_to.cross(n).normalized()
    R = Matrix((x_to, y_to, n)).transposed().to_4x4()
    return R @ Matrix.Translation(-c)


def render_icon(parts, path, glow_items=False):
    """parts: [(piece name, matrix, material kwargs)]. Writes a SIZE x SIZE icon."""
    made = []
    for name, M, kw in parts:
        kw = dict(kw)
        kw.setdefault("ramp", RAMP)
        made.append(st.instance(ALL[name], M, **kw))
    pts = st.px_points(made)
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    ext = max(max(xs) - min(xs), max(ys) - min(ys))
    # Scale the camera so the model fills SIZE - 2 * PAD pixels.
    full = ext * SIZE / (SIZE - 2 * PAD)
    k = SIZE * ir.SS / full          # 4x pixels per 4x-unit
    cam = st.cam
    cam.location = st.RIGHT * (cx / ir.K4) - st.UP * (cy / ir.K4) - st.FWD * 120.0
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = full / ir.K4
    cam.data.clip_start, cam.data.clip_end = 0.1, 400.0
    st.sc.render.resolution_percentage = 100
    st.sc.render.resolution_x = st.sc.render.resolution_y = SIZE * ir.SS
    tmp = path[:-4] + "_4x.png"
    st.sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    a = ir.load_rgba(tmp)
    for ob in made:
        bpy.data.objects.remove(ob)
    out = ir.ink_outline(ir.downsample(a))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    ir.save_rgba(out, path)


def one(name, **kw):
    pose = weapon_pose(ALL[name]) if name.startswith("W") else standing(ALL[name])
    return [(name, pose, kw)]


def group(*entries):
    """entries: (name, (x, y, z) offset in units of the first piece's size, z rotation deg, scale, kw)"""
    out = []
    ref = None
    for name, off, rot, s, kw in entries:
        ob = ALL[name]
        mn, mx = pack_split.bounds([ob])
        size = max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
        if ref is None:
            ref = size
        M = Matrix.Translation(Vector(off) * ref) @ Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Diagonal(Vector((s, s, s, 1))) @ standing(ob)
        out.append((name, M, kw))
    return out


# --- Item icons (paths from data/items.json) ------------------------------------
ITEMS = {
    # a corked flask of bright green herbal tea
    "herbal_tea": one("P014", recolor=[(GREEN, 0.3, 0.12, 1.2, 1.9)], glow=("#7cc66b", 0.2, 0.3, 0.1)),
    # a corked green bottle turned amber
    "spiced_cider": one("P021", recolor=[(GREEN, ORANGE, 0.12, 1.25, 1.35)]),
    # the clasp jar, glowing violet
    "glowing_resin": one("P005", tint="#c6a8ff", glow=("#a07cf0", 0.35, 0.0, 0.5)),
    # three river stones
    "rhythm_stones": group(("P009", (0, 0, 0), 0, 1.0, {"tint": "#8a8f99"}),
                           ("P009", (0.9, 0.15, 0), 70, 0.8, {"tint": "#77736e"}),
                           ("P009", (0.25, -0.85, 0), 140, 0.7, {"tint": "#a09a92"})),
    # a bundle of grey, ashen stakes
    "ashen_bark": one("I006", desat=0.75, tint="#c8c0cc"),
    # a little wooden crate
    "bakery_parcel": one("I049", recolor=[(ORANGE, 0.08, 0.15, 1.1, 1.45)]),
    # a slim silver rod with an orb
    "tuning_rod": one("W013", desat=0.85, tint="#d6dff0", glow=("#c0c8d8", 0.15, 0.0, 0.5)),
}

# --- HUD icons -------------------------------------------------------------------
HUD = {
    "hud_coins": one("P028", recolor=[(ORANGE, 0.1, 0.1, 1.05, 1.15)]),
    "hud_stamina": one("P000"),
    "hud_magic": one("P023", recolor=[(RED, PURPLE, 0.1, 1.0, 1.25)], glow=("#a07cf0", 0.5, PURPLE, 0.1)),
    "hud_bag": one("I069"),
    "hud_wardrobe": one("I039", recolor=[(RED, PURPLE, 0.08, 0.9, 1.3)]),
    "hud_stats": one("W012"),
    "hud_bonds": one("P013", recolor=[(RED, 0.95, 0.06, 1.1, 1.4)], glow=("#e86a8a", 0.35, 0.95, 0.06)),
    "hud_quests": one("P018"),
    "hud_save": one("P027"),
}

# --- Library: every potion-pack prop and every separate weapon ---------------------
LIB_NAMES = {
    "P000": "meat_on_bone", "P001": "lantern_standing", "P002": "lantern_hanging", "P003": "candles_melted",
    "P004": "jar", "P005": "jar_clasp", "P006": "candle_stub", "P007": "candles_cluster", "P008": "candlestick",
    "P009": "stone", "P010": "bowl", "P011": "bowl_liquid", "P012": "alchemy_flask_stand", "P013": "potion_round",
    "P014": "flask_green", "P015": "flask_red", "P016": "bottle_large", "P017": "test_tube", "P018": "book",
    "P019": "vial_blue", "P020": "vial_tall_red", "P021": "bottle_green", "P022": "test_tube_rack",
    "P023": "potion_diamond", "P024": "candle_holder_scrolls", "P025": "coin", "P026": "coin_stacks",
    "P027": "quill_and_ink", "P028": "coin_pile",
}
# Weapon groups that the split leaves fused (crossed in the source sheet) are skipped.
FUSED_WEAPONS = {"W004", "W005", "W009", "W011", "W014", "W016"}

# Merge: build_gems.py writes its own entries into the same file.
_lib = os.path.join(PROJECT, "data", "icon_library.json")
catalogue = json.load(open(_lib, encoding="utf-8")) if os.path.exists(_lib) else {}
for _k in ("items", "hud", "library"):
    catalogue.setdefault(_k, {})
for iid, parts in ITEMS.items():
    rel = f"items/{iid}.png"
    render_icon(parts, os.path.join(PROJECT, "assets", rel))
    catalogue["items"][iid] = rel
for hid, parts in HUD.items():
    rel = f"icons/{hid}.png"
    render_icon(parts, os.path.join(PROJECT, "assets", rel))
    catalogue["hud"][hid] = rel
for pid, nm in LIB_NAMES.items():
    if pid in P:
        rel = f"icons/lib/{nm}.png"
        render_icon(one(pid), os.path.join(PROJECT, "assets", rel))
        catalogue["library"][nm] = {"path": rel, "source": pid, "kind": "prop"}
wi = 0
for wid in sorted(W):
    if wid in FUSED_WEAPONS:
        continue
    nm = f"weapon_{wi:02d}"
    wi += 1
    rel = f"icons/lib/{nm}.png"
    render_icon(one(wid), os.path.join(PROJECT, "assets", rel))
    catalogue["library"][nm] = {"path": rel, "source": wid, "kind": "weapon"}

catalogue["_doc"] = ("Generated by tools/blender/build_icons.py (potion / weapon / interior packs) and "
                     "tools/blender/build_gems.py (gems, magic bottle, ribbon). items: icons written to the items' "
                     "own icon paths; hud: HUD / menu icons; library: spare renders for future items.")
with open(os.path.join(PROJECT, "data", "icon_library.json"), "w", encoding="utf-8") as f:
    json.dump(catalogue, f, indent=1)
print("icons:", len(catalogue["items"]), "items,", len(catalogue["hud"]), "hud,", len(catalogue["library"]), "library")
