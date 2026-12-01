"""Renders interior decorations from IsometricSetup.blend (interior + potions +
weapons packs) as furniture sprites, with the same camera, scale and cel look
as build_interiors.py.

    blender -b --disable-autoexec <abs>/IsometricSetup.blend --python tools/blender/build_interior_pack.py -- <project_dir>

Writes assets/interior/pack_*.png and data/interior_pack.json, which DB merges
into the "furniture" of interiors.json (so re-running build_interiors.py
never drops these). Every entry has the usual sprite / anchor / size / rot and:

  kind    "floor" (stands on its tile, blocks it), "flat" (rugs: drawn on the
          floor under everyone, walkable), "hang" (chandeliers: high up,
          walkable) or "wall" (hangs on the room-facing side of a back-wall
          tile: rot 0 for the y = 0 wall, rot 1 for the x = 0 wall)
  lights  [{"p": [x, y] sprite pixel, "kind": "flame" | "glow", "color", "r"}]
          drawn by the game as flickering flames / soft glows (shaders/flame.gdshader)
"""
import bpy, bmesh, sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mathutils import Vector, Matrix
import pack_split
import iso_render as ir

PROJECT = sys.argv[sys.argv.index("--") + 1]
OUT = os.path.join(PROJECT, "assets", "interior")
os.makedirs(OUT, exist_ok=True)
SS = ir.SS

st = ir.Stage()
ALL = {}
ALL.update(pack_split.split("InteriorDecoration", "I", 0.05))
ALL.update(pack_split.split("PotionsAndStuf", "P", 0.02))
ALL.update(pack_split.split("Weapons", "W", 0.0))

RED, ORANGE, YELLOW, GREEN, CYAN, BLUE, PURPLE = 0.0, 0.07, 0.14, 0.33, 0.5, 0.6, 0.78
FLAME = "#ffc870"
WALL_FACE = 1.0      # the room-facing side of a wall tile is 1 unit (half a tile) from its centre


def clipped(name, zmax_frac, zmin_frac=0.0):
    """A copy of a piece without the faces above zmax_frac of its height
    or below zmin_frac (a rug's tassel hanging under it)."""
    src = ALL[name]
    key = f"{name}_clip{zmax_frac}_{zmin_frac}"
    if key in ALL:
        return key
    mn, mx = pack_split.bounds([src])
    zcut = mn.z + (mx.z - mn.z) * zmax_frac
    zlow = mn.z + (mx.z - mn.z) * zmin_frac
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if max(v.co.z for v in f.verts) > zcut or min(v.co.z for v in f.verts) < zlow], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    me = bpy.data.meshes.new(key)
    bm.to_mesh(me)
    bm.free()
    for m in src.data.materials:
        me.materials.append(m)
    ob = bpy.data.objects.new(key, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.hide_render = True
    ALL[key] = ob
    return key


def base_of(name):
    mn, mx = pack_split.bounds([ALL[name]])
    return mn, mx, Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))


def part(name, s, at=(0, 0, 0), rot=0.0, pre=None, **kw):
    """One piece: scaled by s, base centre moved to `at` (game units), turned
    `rot` degrees about Z. pre: an extra matrix applied first (lay down, ...)."""
    return {"name": name, "s": s, "at": Vector(at), "rot": rot, "pre": pre, "kw": kw}


def top(p):
    """Height of the top of a part (after its scale)."""
    mn, mx, _ = base_of(p["name"])
    return (mx.z - mn.z) * p["s"]


def matrix_of(p):
    _, _, b = base_of(p["name"])
    M = Matrix.Diagonal(Vector((p["s"],) * 3 + (1,))) @ Matrix.Translation(-b)
    if p["pre"] is not None:
        M = p["pre"] @ M
    return Matrix.Translation(p["at"]) @ Matrix.Rotation(math.radians(p["rot"]), 4, "Z") @ M


def on_wall(lift):
    """For wall pieces: built facing -Y at the origin, then pushed onto the
    room side of the wall tile and lifted."""
    return Matrix.Translation(Vector((0, -WALL_FACE - 0.04, lift)))


def wall_weapon(name, angle, s, dx=0.0):
    """A weapon from the sheet (flat along Y, head at -Y) hung flat on a -Y
    facing wall, head up, turned `angle` degrees from vertical."""
    mn, mx = pack_split.bounds([ALL[name]])
    c = (mn + mx) / 2
    a = math.radians(angle)
    up = Vector((math.sin(a), 0, math.cos(a)))
    n = Vector((0, -1, 0))
    y_to = -up
    x_to = y_to.cross(n).normalized()
    R = Matrix((x_to, y_to, n)).transposed().to_4x4()
    return {"name": name, "s": s, "at": Vector((0, 0, 0)), "rot": 0.0, "kw": {},
            "pre_full": Matrix.Translation(Vector((dx, 0, 0))) @ R @ Matrix.Diagonal(Vector((s, s, s, 1))) @ Matrix.Translation(-c)}


# Items on the little side table (I119 at 0.6: top at 1.44 units).
TABLE = part("I119", 0.6)
TT = top(TABLE) - 0.03
POTIONS = 0.33

PIECES = {
    # --- floor ------------------------------------------------------------------
    "barrel_oak": dict(parts=[part("I067", 0.32)]),
    "crate_iron": dict(parts=[part("I029", 0.3)], rots=[0, 90]),
    "crate_stack": dict(parts=[part("I041", 0.3), part("I049", 0.22, (0.05, 0.05, 4.2 * 0.3 - 0.02), 20)], rots=[0, 90]),
    "chest_gold": dict(parts=[part("I069", 0.3)], rots=[0, 90]),
    "chest_blue": dict(parts=[part("I107", 0.3)], rots=[0, 90]),
    "painted_box": dict(parts=[part("I045", 0.26)]),
    "urn": dict(parts=[part("I103", 0.42)]),
    "vase": dict(parts=[part("I081", 0.45)]),
    "jug": dict(parts=[part("I097", 0.42)], rots=[0, 90]),
    "amphora": dict(parts=[part("I108", 0.42)]),
    "pottery": dict(parts=[part("I117", 0.33)], rots=[0, 90]),
    "bench": dict(parts=[part("I050", 0.24)], rots=[0, 90]),
    "stool_round": dict(parts=[part("I106", 0.32)]),
    "side_table": dict(parts=[part("I119", 0.6)], rots=[0, 90]),
    "chair_high": dict(parts=[part("I120", 0.42)], rots=[0, 90]),
    "iron_stove": dict(parts=[part("I042", 0.28)], rots=[0, 90]),
    "drum": dict(parts=[part("I118", 0.36)]),
    "wine_cask": dict(parts=[part("I001", 0.085)], rots=[0, 90]),
    "crystal_pedestal": dict(parts=[part("I047", 0.36, recolor=[(CYAN, 0.74, 0.12, 0.55, 1.15)],
                                         glow=("#d0b8ff", 0.9, 0.74, 0.1))],
                             lights=[("I047", "top", "glow", "#c8a8ff", 22)]),
    "barrel_candles": dict(parts=[part("I114", 0.3)], rots=[0, 90], lights=[("I114", "wicks", "flame", FLAME, 8, (0.6, 1.0))]),
    "candles_crate": dict(parts=[part("I049", 0.25), part("P007", 0.5, (0, 0, 4.1 * 0.25 - 0.02))],
                          lights=[("P007", "wicks", "flame", FLAME, 8)]),
    "lantern_barrel": dict(parts=[part("I067", 0.32), part("P001", 0.42, (0, 0, 4.3 * 0.32 - 0.02))],
                           lights=[("P001", "middle", "glow", "#ffd68a", 18)]),
    "potion_shelf": dict(parts=[TABLE,
                                part("P013", POTIONS, (-0.32, 0.18, TT)),
                                part("P015", POTIONS, (0.05, 0.25, TT), 30),
                                part("P020", POTIONS, (0.35, 0.05, TT)),
                                part("P023", POTIONS, (-0.05, -0.2, TT), 15, glow=("#e05050", 0.3, RED, 0.06)),
                                part("P019", POTIONS, (0.3, -0.3, TT))], rots=[0, 90]),
    "reading_table": dict(parts=[TABLE,
                                 part("P018", POTIONS, (-0.1, 0.05, TT + 0.06), 20, Matrix.Rotation(math.radians(90), 4, "Y")),
                                 part("P027", POTIONS, (0.3, -0.25, TT), -30),
                                 part("P006", POTIONS, (-0.35, -0.3, TT))], rots=[0, 90],
                          lights=[("P006", "wicks", "flame", FLAME, 8)]),
    "alchemy_table": dict(parts=[TABLE,
                                 part("P022", POTIONS, (-0.2, 0.1, TT), 10),
                                 part("P016", POTIONS, (0.3, 0.2, TT)),
                                 part("P005", POTIONS * 0.8, (0.25, -0.3, TT), glow=("#a07cf0", 0.3, 0.0, 0.5), tint="#c6a8ff"),
                                 part("P017", POTIONS, (-0.35, -0.3, TT))], rots=[0, 90]),
    # --- flat: rugs ---------------------------------------------------------------
    "rug_runner": dict(parts=[part(clipped("I126", 1.0, 0.45), 0.25)], rots=[0, 90], kind="flat"),
    # --- hanging ------------------------------------------------------------------
    "chandelier": dict(parts=[part("I063", 0.3, (0, 0, 1.25))], kind="hang",
                       lights=[("I063", "wicks", "flame", FLAME, 9, (0.0, 0.5))]),
    # --- on the back walls ------------------------------------------------------------
    "banner_red": dict(parts=[part("I039", 0.24, rot=90)], kind="wall", lift=0.55),
    "banner_green": dict(parts=[part("I039", 0.24, rot=90, recolor=[(RED, GREEN, 0.08, 0.85, 1.2)])], kind="wall", lift=0.55),
    "banner_blue": dict(parts=[part("I039", 0.24, rot=90, recolor=[(RED, BLUE, 0.08, 0.9, 1.25)])], kind="wall", lift=0.55),
    "banner_gold": dict(parts=[part("I039", 0.24, rot=90, recolor=[(RED, 0.12, 0.08, 1.0, 1.5)])], kind="wall", lift=0.55),
    "banner_purple": dict(parts=[part("I039", 0.24, rot=90, recolor=[(RED, PURPLE, 0.08, 0.9, 1.3)])], kind="wall", lift=0.55),
    "weapons_pair": dict(parts=[wall_weapon("W007", 8, 0.6, -0.42), wall_weapon("W012", -8, 0.6, 0.42)], kind="wall", lift=1.5),
    "wall_lantern": dict(parts=[part("P002", 0.7)], kind="wall", lift=1.15, depth=0.3,
                         lights=[("P002", "middle", "glow", "#ffd68a", 18)]),
}


def light_points(name, M, mode, band=(0.0, 1.0)):
    """band: keep only points between these fractions of the piece's height
    (drops a chandelier's chain top, a barrel's tap)."""
    ob = ALL[name]
    if mode == "wicks":
        pts = [M @ ob.matrix_world @ v.co for v in ob.data.vertices]
        z0, z1 = min(p.z for p in pts), max(p.z for p in pts)
        return [q for q in ir.wick_points(ob, M) if z0 + band[0] * (z1 - z0) - 1e-4 <= q.z <= z0 + band[1] * (z1 - z0) + 1e-4]
    pts = [M @ ob.matrix_world @ v.co for v in ob.data.vertices]
    if mode == "top":
        return [max(pts, key=lambda p: p.z)]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    c = (mn + mx) / 2
    c.z = mn.z + (mx.z - mn.z) * 0.42      # lantern glass sits a little below the middle
    return [c]


catalogue = {}
for fid, spec in PIECES.items():
    kind = spec.get("kind", "floor")
    rots = spec.get("rots", [0, 90] if kind == "wall" else [0])
    catalogue[fid] = []
    for ri, rot in enumerate(rots):
        R = Matrix.Rotation(math.radians(rot), 4, "Z")
        made = []
        mats = {}
        for p in spec["parts"]:
            if "pre_full" in p:
                M = p["pre_full"]
            else:
                M = matrix_of(p)
            if kind == "wall":
                depth = spec.get("depth", 0.0)
                M = on_wall(spec.get("lift", 0.5)) @ Matrix.Translation(Vector((0, -depth, 0))) @ M
            M = R @ M
            mats[p["name"]] = M
            made.append(st.instance(ALL[p["name"]], M, **p["kw"]))
        frame = st.frame_of(made)
        x0, y0, x1, y1 = frame
        lights = []
        for lname, mode, lk, col, rad, *band in spec.get("lights", []):
            for q in light_points(lname, mats[lname], mode, *band):
                px = (q.dot(st.RIGHT) * ir.K4 - x0) / SS
                py = (-q.dot(st.UP) * ir.K4 - y0) / SS
                if all(abs(px - l["p"][0]) + abs(py - l["p"][1]) > 2.5 for l in lights):
                    lights.append({"p": [round(px, 1), round(py, 1)], "kind": lk, "color": col, "r": rad})
        a = st.shot(made, os.path.join(OUT, f"pack_{fid}_{ri}_4x.png"), frame)
        ir.save_rgba(ir.downsample(a), os.path.join(OUT, f"pack_{fid}_{ri}.png"))
        e = {"sprite": f"interior/pack_{fid}_{ri}.png", "anchor": [-x0 // SS, -y0 // SS],
             "size": [(x1 - x0) // SS, (y1 - y0) // SS], "kit": "pack", "rot": rot, "kind": kind}
        if lights:
            e["lights"] = lights
        catalogue[fid].append(e)
    print("pack", fid, kind, len(rots), "lights", len(catalogue[fid][0].get("lights", [])))

doc = {"_doc": "Generated by tools/blender/build_interior_pack.py from IsometricSetup.blend; merged into the furniture of "
               "interiors.json. kind: floor | flat (rug, walkable, under everyone) | hang (walkable, high) | wall (on a "
               "back-wall tile: rot 0 = y 0 wall, rot 1 = x 0 wall). lights: sprite pixels of flames / glows.",
       "furniture": catalogue}
with open(os.path.join(PROJECT, "data", "interior_pack.json"), "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=1)
print("wrote interior_pack.json", len(catalogue), "pieces")
