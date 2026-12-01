"""Builds and captures the game's buildings from the aligned modular kit.

    blender -b --disable-autoexec IsometricTemp2_aligned.blend \
        --python tools/blender/build_buildings.py -- <project_dir> [map_id ...]

For every connected footprint of bld_* tiles in the given maps (default: town):
  * assembles a building on the 0.816-cube grid (1 module = 1 tile) from the kit:
    shop-front or house ground floor, upper storeys with a seeded mix of windows,
    balconies and blank walls, string-course ledges, cornice, mansard roof,
    dormers and flat roof caps. Only the two faces the camera sees are built.
  * gives it cel-shaded materials from data/building_styles.json, with a palette
    variant and small colour jitter per building (ground and upper floors differ).
  * renders it with the iso camera at 4x (256 px per tile), downsamples to the
    game's 64 px per tile with a crisp alpha edge, and renders a window-light mask
    used for the night glow.
Writes assets/buildings/<id>.png, <id>_lights.png and data/buildings.json.
"""
import bpy, sys, os, json, math, random, zlib, colorsys, time
import numpy as np
from mathutils import Vector, Matrix, Quaternion

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PROJECT = ARGS[0]
MAPS = ARGS[1:] or ["town"]
SS = 4                                         # supersampling factor
PX_PER_UNIT = 64.0 / (2.0 * math.sqrt(2.0))   # screen px per world unit at 1x (64 px per tile)
K4 = PX_PER_UNIT * SS
OUT_DIR = os.environ.get("BUILD_OUT") or os.path.join(PROJECT, "assets", "buildings")
# BUILD_ONLY=id1,id2 rebuilds just those buildings and keeps the others' entries.
ONLY = [s for s in os.environ.get("BUILD_ONLY", "").split(",") if s]
os.makedirs(OUT_DIR, exist_ok=True)

sc = bpy.context.scene
objs = {o.name: o for o in bpy.data.objects}
CAM = sc.camera
QROT = CAM.matrix_world.to_quaternion()
RIGHT, UP, FWD = QROT @ Vector((1, 0, 0)), QROT @ Vector((0, 1, 0)), QROT @ Vector((0, 0, -1))

# ---------------------------------------------------------------- kit metrics
def bbox(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))

L1 = objs["window square.007"].matrix_world.translation.z     # top of a shop ground floor / floor line
L2 = objs["roof decor.007"].matrix_world.translation.z        # wall top (cornice origin)
L3 = bbox(objs["roof panel.003"])[0].z                         # slope start
L4 = bbox(objs["flat roof edge.004"])[0].z                     # flat roof
HS = L2 - L1                                                   # storey height
# part -> its cell origin in the aligned kit (front-left-bottom of its module)
KIT = {
    "shopfront":     ("bottom floor front.003", (3, -1, 0.0)),
    "ground_wall":   ("side wall low.003", (9, -1, 0.0)),
    "blank":         ("side wall.008", (15, -1, 0.0)),
    "balcony_door":  ("door rounded.001", (5, -1, L1)),
    "window_plain":  ("window square.007", (7, -1, L1)),
    "window_balcony": ("window square.006", (9, -1, L1)),
    "window_arch":   ("window triangle.003", (13, -1, L1)),
    "ledge":         ("concrete ledge.001", (7, -1, L1)),
    "cornice_a":     ("roof decor.007", (7, -1, L2)),
    "cornice_b":     ("roof decor middle.001", (9, -1, L2)),
    "dormer":        ("top part backup.001", (5, -1, L2)),
    "slope_corner":  ("roof corner.016", (7, -1, L3)),
    "slope_trim":    ("roof edge detailed.007", (7, -1, L3)),
    "slope":         ("roof panel.003", (9, -1, L3)),
    "flat_centre":   ("flat roof centre.001", (5, 1, L4)),
    "flat_edge":     ("flat roof edge.004", (9, -1, L4)),
    "flat_corner":   ("flat roof corner.007", (7, -1, L4)),
}
# Parts whose source cell is a floor line (placed at a storey's floor) vs the ground.
FLOOR_PARTS = {"balcony_door", "window_plain", "window_balcony", "window_arch", "ledge"}

for o in bpy.data.objects:
    if o.type != "CAMERA":
        o.hide_render = True

# ---------------------------------------------------------------- render setup
sc.render.engine = "BLENDER_EEVEE"
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.view_settings.look = "None"
sc.view_settings.exposure = 0.0
sc.view_settings.gamma = 1.0
try:
    sc.eevee.taa_render_samples = 16
except Exception:
    pass
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
if sc.world and sc.world.node_tree:
    bg = sc.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.06, 0.065, 0.08, 1.0)
        bg.inputs["Strength"].default_value = 1.0
sun_data = bpy.data.lights.new("BuildSun", "SUN")
sun_data.energy = 3.2
sun_data.angle = math.radians(1.0)
sun = bpy.data.objects.new("BuildSun", sun_data)
sc.collection.objects.link(sun)
# Light from the upper left of the screen: the front (left) face is lit, the right face shaded.
sun.rotation_euler = Vector((0.6, 1.0, -1.6)).normalized().to_track_quat("-Z", "Y").to_euler()

BRICK = next((i for i in bpy.data.images if "brick_Base_color" in i.name), None)


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def lin(rgb):
    return tuple(srgb_to_linear(c) for c in rgb) + (1.0,)


def sock(node, name, kind, out=False):
    for s in (node.outputs if out else node.inputs):
        if s.name == name and s.type == kind:
            return s
    raise KeyError(f"{node.bl_idname}.{name}:{kind}")


def cel_material(name, rgb, textured=False):
    """Toon material: lighting is banded into 3 flat tones (Shader to RGB + constant ramp)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
    diff.inputs["Color"].default_value = (1, 1, 1, 1)
    s2r = nt.nodes.new("ShaderNodeShaderToRGB")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.0, (0.5, 0.52, 0.62, 1)     # shade: cool and dark
    els[1].position, els[1].color = 0.2, (0.8, 0.8, 0.82, 1)      # mid
    e = els.new(0.62)
    e.color = (1.05, 1.02, 0.97, 1)                                # lit: slightly warm
    base = nt.nodes.new("ShaderNodeRGB")
    base.outputs[0].default_value = lin(rgb)
    colour = sock(base, "Color", "RGBA", True)
    if textured and BRICK is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = BRICK
        bw = nt.nodes.new("ShaderNodeRGBToBW")
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.1
        mr.inputs["From Max"].default_value = 0.7
        mr.inputs["To Min"].default_value = 0.78
        mr.inputs["To Max"].default_value = 1.12
        nt.links.new(tex.outputs["Color"], bw.inputs["Color"])
        nt.links.new(bw.outputs["Val"], mr.inputs["Value"])
        mul0 = nt.nodes.new("ShaderNodeMix")
        mul0.data_type = "RGBA"
        mul0.blend_type = "MULTIPLY"
        mul0.inputs[0].default_value = 1.0
        nt.links.new(colour, sock(mul0, "A", "RGBA"))
        nt.links.new(mr.outputs["Result"], sock(mul0, "B", "RGBA"))
        colour = sock(mul0, "Result", "RGBA", True)
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs[0].default_value = 1.0
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(diff.outputs["BSDF"], s2r.inputs["Shader"])
    nt.links.new(s2r.outputs["Color"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], sock(mul, "A", "RGBA"))
    nt.links.new(colour, sock(mul, "B", "RGBA"))
    nt.links.new(sock(mul, "Result", "RGBA", True), em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m


def flat_material(name, rgba):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = rgba
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m


# Invisible ground: hides geometry below z = 0 (sunk plinths) and keeps the alpha clean.
_hold = bpy.data.materials.new("GroundHoldout")
_hold.use_nodes = True
_hold.node_tree.nodes.clear()
_ho = _hold.node_tree.nodes.new("ShaderNodeOutputMaterial")
_hh = _hold.node_tree.nodes.new("ShaderNodeHoldout")
_hold.node_tree.links.new(_hh.outputs[0], _ho.inputs["Surface"])
_gmesh = bpy.data.meshes.new("GroundHoldout")
_gmesh.from_pydata([(-200, -200, 0), (200, -200, 0), (200, 200, 0), (-200, 200, 0)], [], [(0, 1, 2, 3)])
_gmesh.materials.append(_hold)
GROUND = bpy.data.objects.new("GroundHoldout", _gmesh)
sc.collection.objects.link(GROUND)

# The light mask stores lamp intensity only (red channel); the game shader colours it.
LIGHT_ON = flat_material("LightMaskOn", (1.0, 1.0, 1.0, 1.0))
DOOR_ON = flat_material("DoorMask", (1.0, 1.0, 1.0, 1.0))


def up_material():
    """Data pass: G = how much a surface faces up (where snow settles)."""
    m = bpy.data.materials.new("UpMask")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = 0.35
    mr.inputs["From Max"].default_value = 0.8
    comb = nt.nodes.new("ShaderNodeCombineColor")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(geo.outputs["Normal"], sep.inputs["Vector"])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], comb.inputs["Green"])
    nt.links.new(comb.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m


UP_MASK = up_material()
LIGHT_DIM = flat_material("LightMaskDim", (0.3, 0.3, 0.3, 1.0))
LIGHT_OFF = flat_material("LightMaskOff", (0.0, 0.0, 0.0, 1.0))


def jitter(rgb, rng, j, amount=1.0):
    h, s, v = colorsys.rgb_to_hsv(*rgb)
    h = (h + rng.uniform(-1, 1) * j["hue"] * amount) % 1.0
    s = min(1, max(0, s + rng.uniform(-1, 1) * j["sat"] * amount))
    v = min(1, max(0, v + rng.uniform(-1, 1) * j["val"] * amount))
    return colorsys.hsv_to_rgb(h, s, v)


def material_set(bid, pal, rng, jit):
    def c(key):
        return hex_rgb(pal[key])
    wg = jitter(c("wall_ground"), rng, jit)
    wu = jitter(c("wall_upper"), rng, jit)
    roof = jitter(c("roof"), rng, jit, 0.7)
    dark = lambda rgb, f: tuple(x * f for x in rgb)
    mats = {}
    for tag, wall in (("g", wg), ("u", wu)):
        mats[("brick tile.001", tag)] = cel_material(f"{bid}_wall_{tag}", wall, True)
        mats[("dark brick.001", tag)] = cel_material(f"{bid}_wdark_{tag}", dark(wall, 0.72), True)
        mats[("diamond.001", tag)] = cel_material(f"{bid}_diamond_{tag}", c("accent"), True)
    common = {
        "light.001": cel_material(f"{bid}_stone", c("stone")),
        "Trim 1.001": cel_material(f"{bid}_trim", c("trim")),
        "trim 2.001": cel_material(f"{bid}_trim2", dark(c("trim"), 0.86)),
        "roof.001": cel_material(f"{bid}_roof", roof),
        "unique texture.001": None,   # the main window panes: same glass as window.001 (glows at night)
        "window.001": cel_material(f"{bid}_glass", c("glass")),
        "test.001": cel_material(f"{bid}_accent", c("accent")),
    }
    common["unique texture.001"] = common["window.001"]
    for k, m in common.items():
        mats[(k, "g")] = m
        mats[(k, "u")] = m
    # Flat roofs: a lighter, desaturated take on the roof colour (tar / lead), not the trim colour.
    flat = tuple(min(1.0, x * 0.75 + 0.18) for x in roof)
    mats[("flat", "u")] = cel_material(f"{bid}_flatroof", flat)
    return mats


# ---------------------------------------------------------------- assembly
def place(coll, kind, target, face, tag, mats, made):
    """Copies a kit part into the building. face 'front' (wall on -Y) or 'right' (wall on +X)."""
    name, src = KIT[kind]
    part = objs[name]
    ob = part.copy()
    ob.hide_render = False
    coll.objects.link(ob)
    m = Matrix.Translation(Vector(target))
    if face == "right":
        m = m @ Matrix.Rotation(math.radians(90), 4, "Z")
    ob.matrix_world = m @ Matrix.Translation(-Vector(src)) @ part.matrix_world
    for slot in ob.material_slots:
        orig = slot.material.name if slot.material else ""
        slot.link = "OBJECT"
        if kind == "flat_centre" or (kind in ("flat_edge", "flat_corner") and orig in ("light.001", "roof.001")):
            slot.material = mats[("flat", "u")]
        else:
            slot.material = mats.get((orig, tag), mats.get(("Trim 1.001", tag)))
    made.append(ob)
    return ob


def pick(rng, weights):
    keys = list(weights.keys())
    return rng.choices(keys, weights=[float(weights[k]) for k in keys])[0]


def build(b, style, mats, rng):
    coll = bpy.data.collections.new(b["id"])
    sc.collection.children.link(coll)
    made = []
    doors = []                   # entrance modules (rendered into the door mask)
    w, h, n = b["w"], b["h"], int(style.get("storeys", 2))
    shop = style.get("ground", "house") == "shop" and w >= 3
    g_height = L1 if shop else HS
    wall_top = g_height + (n - 1) * HS
    yf = -(2 * h - 1)            # front wall plane
    xr = 2 * w - 1               # right wall plane
    upper_w = style.get("upper", {"window_plain": 1})
    house_ground = {k: v for k, v in upper_w.items() if k in ("window_plain", "window_arch", "blank")} or {"window_plain": 1}

    def faces():
        for i in range(w):
            yield "front", i, (-1 + 2 * i, yf)
        for j in range(h):
            yield "right", j, (xr, yf + 2 * j)

    # Ground floor
    door = b.get("door")
    shop_cols = set()
    if shop:
        d = door if door is not None else w // 2
        starts = [min(max(d - 1, 0), w - 3)]
        # Wide fronts get a second shop front in a free run of 3 modules.
        free = [i for i in range(0, w - 2) if all(abs(i + k - (starts[0] + 1)) > 1 + 0 for k in range(3))
                and not any(starts[0] <= i + k < starts[0] + 3 for k in range(3))]
        if free and rng.random() < float(style.get("extra_shopfront", 0.6)):
            starts.append(rng.choice(free))
        for st in starts:
            ob = place(coll, "shopfront", (-1 + 2 * st, yf, 0.0), "front", "g", mats, made)
            if st == starts[0] and door is not None:
                doors.append(ob)
            shop_cols.update(range(st, st + 3))
    ground_win = {"window_plain": 2, "window_arch": 1}
    for face, i, (x, y) in faces():
        if face == "front" and i in shop_cols:
            continue
        if shop:
            if rng.random() < float(style.get("ground_windows", 0.75)):
                # Raised ground-floor window (Dutch "bel-etage"): an upper-floor window on a
                # plinth. The plinth is a wall module sunk below the ground, which the holdout
                # ground plane hides, so only its top shows.
                zw = L1 - HS
                place(coll, pick(rng, ground_win), (x, y, zw), face, "g", mats, made)
                place(coll, "blank", (x, y, zw - HS), face, "g", mats, made)
                place(coll, "ledge", (x, y, zw), face, "g", mats, made)
            else:
                place(coll, "ground_wall", (x, y, 0.0), face, "g", mats, made)
        elif face == "front" and i == (door if door is not None else -1):
            doors.append(place(coll, "balcony_door", (x, y, 0.0), face, "g", mats, made))
        else:
            kind = pick(rng, house_ground)
            place(coll, kind, (x, y, 0.0), face, "g", mats, made)
    # Upper storeys: one module pattern per storey, mirrored on the side face for rhythm.
    for k in range(1, n):
        z = g_height + (k - 1) * HS
        pattern = [pick(rng, upper_w) for _ in range(max(w, h))]
        for face, i, (x, y) in faces():
            kind = pattern[i % len(pattern)]
            place(coll, kind, (x, y, z), face, "u", mats, made)
            if style.get("ledge", False):
                place(coll, "ledge", (x, y, z), face, "u", mats, made)
    # Cornice, mansard slopes and dormers
    cornice = rng.choice(["cornice_a", "cornice_b"])
    zs = wall_top + (L3 - L2)
    for face, i, (x, y) in faces():
        last = (face == "front" and i == w - 1) or (face == "right" and i == 0)
        if not last and rng.random() < float(style.get("dormers", 0.0)):
            place(coll, "dormer", (x, y, wall_top), face, "u", mats, made)
            continue
        place(coll, cornice, (x, y, wall_top), face, "u", mats, made)
        if face == "front" and i == w - 1:
            place(coll, "slope_corner", (x, y, zs), face, "u", mats, made)
            place(coll, "slope_trim", (x, y, zs), face, "u", mats, made)
        else:
            place(coll, "slope", (x, y, zs), face, "u", mats, made)
    # Flat roof over the whole footprint
    zf = wall_top + (L4 - L2)
    for q in range(h):
        for i in range(w):
            x0, y0 = -1 + 2 * i, yf + 2 * q
            if q == 0 and i == w - 1:
                place(coll, "flat_corner", (x0, y0, zf), "front", "u", mats, made)
            elif q == 0:
                place(coll, "flat_edge", (x0, y0, zf), "front", "u", mats, made)
            elif i == w - 1:
                place(coll, "flat_edge", (xr, y0, zf), "right", "u", mats, made)
            else:
                place(coll, "flat_centre", (x0, y0, zf), "front", "u", mats, made)
    return coll, made, doors


# ---------------------------------------------------------------- capture
def frame(made):
    xs, ys = [], []
    for ob in made:
        for c in ob.bound_box:
            p = ob.matrix_world @ Vector(c)
            p.z = max(p.z, 0.0)          # anything below the ground is held out
            xs.append(p.dot(RIGHT) * K4)
            ys.append(-p.dot(UP) * K4)
    pad = 6 * SS
    x0 = int(math.floor((min(xs) - pad) / SS)) * SS
    y0 = int(math.floor((min(ys) - pad) / SS)) * SS
    x1 = int(math.ceil((max(xs) + pad) / SS)) * SS
    y1 = int(math.ceil((max(ys) + pad) / SS)) * SS
    return x0, y0, x1, y1


def render_to(path, x0, y0, x1, y1):
    wpx, hpx = x1 - x0, y1 - y0
    cx, cy = (x0 + x1) / 2.0 / K4, (y0 + y1) / 2.0 / K4
    CAM.location = RIGHT * cx - UP * cy - FWD * 60.0
    CAM.data.type = "ORTHO"
    CAM.data.ortho_scale = max(wpx, hpx) / K4
    CAM.data.shift_x = CAM.data.shift_y = 0.0
    CAM.data.clip_start, CAM.data.clip_end = 0.1, 200.0
    sc.render.resolution_x, sc.render.resolution_y = wpx, hpx
    sc.render.resolution_percentage = 100
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def downsample(src_path, dst_path, alpha_from=None):
    img = bpy.data.images.load(src_path)
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(img)
    rgb = a[..., :3] * a[..., 3:4]
    hw, hh = w // SS, h // SS
    rgb = rgb.reshape(hh, SS, hw, SS, 3).mean(axis=(1, 3))
    al = a[..., 3].reshape(hh, SS, hw, SS).mean(axis=(1, 3))
    out = np.zeros((hh, hw, 4), dtype=np.float32)
    mask = (al >= 0.5) if alpha_from is None else alpha_from
    safe = np.maximum(al, 1e-4)[..., None]
    out[..., :3] = np.where(mask[..., None], np.clip(rgb / safe, 0, 1), 0)
    out[..., 3] = mask.astype(np.float32)
    im = bpy.data.images.new(os.path.basename(dst_path), hw, hh, alpha=True)
    im.pixels[:] = out.ravel()
    im.filepath_raw = dst_path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    os.remove(src_path)
    return mask


# ---------------------------------------------------------------- footprints
def load_json(rel):
    with open(os.path.join(PROJECT, rel), encoding="utf-8") as f:
        return json.load(f)


def footprints(map_id):
    m = load_json(f"data/maps/{map_id}.json")
    legend, fill = m.get("legend", {}), m.get("fill", "grass")
    grid = [[legend.get(ch, fill) for ch in row] for row in m["rows"]]
    H, W = len(grid), len(grid[0])
    seen, out = set(), []
    doors = [(o["x"], o["y"]) for o in m.get("objects", []) if o.get("type") == "door"]
    for y in range(H):
        for x in range(W):
            t = grid[y][x]
            if not t.startswith("bld_") or (x, y) in seen:
                continue
            todo, cells = [(x, y)], []
            seen.add((x, y))
            while todo:
                cx, cy = todo.pop()
                cells.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in seen and grid[ny][nx] == t:
                        seen.add((nx, ny))
                        todo.append((nx, ny))
            x0, y0 = min(c[0] for c in cells), min(c[1] for c in cells)
            x1, y1 = max(c[0] for c in cells), max(c[1] for c in cells)
            door = next((dx - x0 for dx, dy in doors if dy == y1 and x0 <= dx <= x1), None)
            out.append({"id": f"{map_id}_{t[4:]}_{x0}_{y0}", "tile": t, "x": x0, "y": y0,
                        "w": x1 - x0 + 1, "h": y1 - y0 + 1, "door": door})
    return out


styles_doc = load_json("data/building_styles.json")
STYLES, JIT = styles_doc["styles"], styles_doc.get("jitter", {"hue": 0.02, "sat": 0.05, "val": 0.05})
result = {}
for map_id in MAPS:
    result[map_id] = []
    for b in footprints(map_id):
        if ONLY and b["id"] not in ONLY:
            continue
        style = STYLES.get(b["tile"])
        if style is None:
            print("no style for", b["tile"])
            continue
        t0 = time.time()
        rng = random.Random(zlib.crc32(b["id"].encode()))
        pal = dict(style["palette"])
        if style.get("palette_variants"):
            pal.update(rng.choice(style["palette_variants"]))
        mats = material_set(b["id"], pal, rng, JIT)
        coll, made, doors = build(b, style, mats, rng)
        x0, y0, x1, y1 = frame(made)
        base = os.path.join(OUT_DIR, b["id"])
        render_to(base + "_4x.png", x0, y0, x1, y1)
        mask = downsample(base + "_4x.png", base + ".png")
        # Window light mask: glass glows, everything else is opaque black.
        # Not every room is lit: each module gets a seeded on / dim / off lamp.
        lrng = random.Random(zlib.crc32((b["id"] + "_lights").encode()))
        for ob in made:
            r = lrng.random()
            lamp = LIGHT_ON if r < 0.5 else (LIGHT_DIM if r < 0.68 else LIGHT_OFF)
            for slot in ob.material_slots:
                slot.material = lamp if (slot.material and slot.material.name.endswith("_glass")) else LIGHT_OFF
        render_to(base + "_lights_4x.png", x0, y0, x1, y1)
        downsample(base + "_lights_4x.png", base + "_lights.png", alpha_from=mask)
        # Door mask: the entrance module in white, everything else opaque black
        # (so parts in front of the door still hide it). Used for the hover glow.
        if doors:
            for ob in made:
                for slot in ob.material_slots:
                    slot.material = DOOR_ON if ob in doors else LIGHT_OFF
            render_to(base + "_door_4x.png", x0, y0, x1, y1)
            downsample(base + "_door_4x.png", base + "_door.png", alpha_from=mask)
        # Snow mask: surfaces facing up (roofs, ledges, sills).
        for ob in made:
            for slot in ob.material_slots:
                slot.material = UP_MASK
        render_to(base + "_data_4x.png", x0, y0, x1, y1)
        downsample(base + "_data_4x.png", base + "_data.png", alpha_from=mask)
        for ob in made:
            bpy.data.objects.remove(ob)
        bpy.data.collections.remove(coll)
        entry = {k: b[k] for k in ("id", "tile", "x", "y", "w", "h")}
        entry.update({"sprite": f"buildings/{b['id']}.png", "lights": f"buildings/{b['id']}_lights.png", "data": f"buildings/{b['id']}_data.png",
                      "door_mask": f"buildings/{b['id']}_door.png" if doors else "",
                      "anchor": [-x0 // SS, -y0 // SS], "size": [(x1 - x0) // SS, (y1 - y0) // SS]})
        result[map_id].append(entry)
        print(f"built {b['id']} {b['w']}x{b['h']} storeys={style.get('storeys')} in {time.time() - t0:.1f}s")

path = os.path.join(PROJECT, "data", "buildings.json")
doc = {"_doc": "Generated by tools/blender/build_buildings.py. Building sprites per map; anchor = pixel of the footprint's first tile centre (x, y)."}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        doc.update(json.load(f))
if ONLY:
    for map_id, entries in result.items():
        keep = [e for e in doc.get(map_id, []) if e["id"] not in {n["id"] for n in entries}]
        result[map_id] = sorted(keep + entries, key=lambda e: [x["id"] for x in doc.get(map_id, [])].index(e["id"])
                                if e["id"] in [x["id"] for x in doc.get(map_id, [])] else 999)
if os.environ.get("BUILD_OUT"):
    path = os.path.join(OUT_DIR, "buildings.json")
doc.update(result)
with open(path, "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=1)
print("wrote", path)
