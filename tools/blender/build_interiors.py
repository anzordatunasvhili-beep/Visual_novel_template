"""Renders interior furniture, doors, floor tiles and wall blocks for the game
from IsometricTemp3.blend (furniture pack + castle dungeon kit).

    blender -b --disable-autoexec IsometricTemp3.blend --python tools/blender/build_interiors.py -- <project_dir> <dungeon_tex_dir> <palette.png>

* First fixes the kits' texture links (see interior_textures.py).
* Every material is turned into a cel material: its texture x a 3-band toon
  ramp x an optional room tint, with emissive maps (candles, potions) kept.
* Furniture is rendered with the same camera and scale as trees and buildings
  (1 tile = 2 x 2 Blender units). Each piece is shrunk if needed so it fits on
  one tile. Its anchor is the pixel of the tile centre under it.
* Floor tiles are exact 64 x 32 pixel diamonds; wall blocks are one tile wide,
  bottom-aligned, in several panel variants.
Writes assets/interior/*.png and data/interiors.json.
"""
import bpy, sys, os, json, math
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
PROJECT, TEX_DIR, PALETTE = ARGS[0], ARGS[1], ARGS[2]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import interior_textures
interior_textures.fix(TEX_DIR, PALETTE)

SS = 4
PX_PER_UNIT = 64.0 / (2.0 * math.sqrt(2.0))
K4 = PX_PER_UNIT * SS
Z_PX = PX_PER_UNIT * math.cos(math.radians(30))     # screen px per unit of height
OUT = os.path.join(PROJECT, "assets", "interior")
os.makedirs(OUT, exist_ok=True)

sc = bpy.context.scene
CAM = sc.camera
Q = CAM.matrix_world.to_quaternion()
RIGHT, UP, FWD = Q @ Vector((1, 0, 0)), Q @ Vector((0, 1, 0)), Q @ Vector((0, 0, -1))
for o in bpy.data.objects:
    if o.type != "CAMERA":
        o.hide_render = True
sc.render.engine = "BLENDER_EEVEE"
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.view_settings.look = "None"
try:
    sc.eevee.taa_render_samples = 16
except Exception:
    pass
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
sun = bpy.data.objects.new("IntSun", bpy.data.lights.new("IntSun", "SUN"))
sun.data.energy = 3.2
sun.data.angle = math.radians(1.0)
sc.collection.objects.link(sun)
sun.rotation_euler = Vector((0.6, 1.0, -1.6)).normalized().to_track_quat("-Z", "Y").to_euler()


def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


def sock(node, name, kind, out=False):
    for s in (node.outputs if out else node.inputs):
        if s.name == name and s.type == kind:
            return s
    raise KeyError(name)


# --- Cel materials --------------------------------------------------------------

def cel_base(name):
    """Returns (material, colour input socket, node tree): colour x toon ramp -> emission."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
    s2r = nt.nodes.new("ShaderNodeShaderToRGB")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.0, (0.52, 0.52, 0.62, 1)
    e[1].position, e[1].color = 0.2, (0.8, 0.79, 0.82, 1)
    n = e.new(0.62)
    n.color = (1.05, 1.02, 0.97, 1)
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type, mul.blend_type = "RGBA", "MULTIPLY"
    mul.inputs[0].default_value = 1.0
    add = nt.nodes.new("ShaderNodeMix")
    add.data_type, add.blend_type = "RGBA", "ADD"
    add.inputs[0].default_value = 1.0
    sock(add, "B", "RGBA").default_value = (0, 0, 0, 1)
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(diff.outputs["BSDF"], s2r.inputs["Shader"])
    nt.links.new(s2r.outputs["Color"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], sock(mul, "A", "RGBA"))
    nt.links.new(sock(mul, "Result", "RGBA", True), sock(add, "A", "RGBA"))
    nt.links.new(sock(add, "Result", "RGBA", True), em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m, sock(mul, "B", "RGBA"), sock(add, "B", "RGBA"), nt


def tinted(nt, col_out, tint):
    if tint is None:
        return col_out
    t = nt.nodes.new("ShaderNodeMix")
    t.data_type, t.blend_type = "RGBA", "MULTIPLY"
    t.inputs[0].default_value = 1.0
    nt.links.new(col_out, sock(t, "A", "RGBA"))
    sock(t, "B", "RGBA").default_value = lin(tint)
    return sock(t, "Result", "RGBA", True)


_cel_cache = {}


def cel_from(src, tint=None, hsv=None):
    """Cel copy of a kit material: same texture (and emissive map) through the
    toon ramp. tint multiplies the colour; hsv = (hue shift, saturation, value)
    recolours palette textures (e.g. purple palette cells into wood)."""
    key = (src.name if src else "", tint, hsv)
    if key in _cel_cache:
        return _cel_cache[key]
    m, col_in, glow_in, nt = cel_base(f"Cel_{key[0]}_{tint}_{hsv}")
    colour = None
    if src and src.use_nodes:
        bsdf = next((n for n in src.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        for l in src.node_tree.links:
            if l.to_node == bsdf and l.from_node.type == "TEX_IMAGE" and l.from_node.image:
                tex = nt.nodes.new("ShaderNodeTexImage")
                tex.image = l.from_node.image
                if l.to_socket.name == "Base Color":
                    colour = tex.outputs["Color"]
                elif l.to_socket.name == "Emission Color":
                    nt.links.new(tex.outputs["Color"], glow_in)
        if colour is None and bsdf is not None:
            rgb = nt.nodes.new("ShaderNodeRGB")
            rgb.outputs[0].default_value = bsdf.inputs["Base Color"].default_value
            colour = rgb.outputs[0]
    if colour is None:
        rgb = nt.nodes.new("ShaderNodeRGB")
        rgb.outputs[0].default_value = (0.7, 0.7, 0.7, 1)
        colour = rgb.outputs[0]
    if hsv is not None:
        hs = nt.nodes.new("ShaderNodeHueSaturation")
        hs.inputs["Hue"].default_value = 0.5 + hsv[0]
        hs.inputs["Saturation"].default_value = hsv[1]
        hs.inputs["Value"].default_value = hsv[2]
        nt.links.new(colour, hs.inputs["Color"])
        colour = hs.outputs["Color"]
    nt.links.new(tinted(nt, colour, tint), col_in)
    _cel_cache[key] = m
    return m


def cel_proc(name, kind, a, b, c=None, scale=1.0, glow=None):
    """Procedural cel materials for floors and wall trims."""
    m, col_in, glow_in, nt = cel_base(name)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.0
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])
    if kind in ("planks", "flagstone", "parquet"):
        br = nt.nodes.new("ShaderNodeTexBrick")
        nt.links.new(mp.outputs["Vector"], br.inputs["Vector"])
        br.inputs["Color1"].default_value = lin(a)
        br.inputs["Color2"].default_value = lin(b)
        br.inputs["Mortar"].default_value = lin(c or "#2a1e18")
        if kind == "planks" or kind == "parquet":
            br.offset, br.squash = 0.5, 1.0
            br.inputs["Brick Width"].default_value = 1.0
            br.inputs["Row Height"].default_value = 0.25
            br.inputs["Mortar Size"].default_value = 0.012
            br.inputs["Scale"].default_value = 1.0
        else:
            br.offset = 0.5
            br.inputs["Brick Width"].default_value = 0.5
            br.inputs["Row Height"].default_value = 0.5
            br.inputs["Mortar Size"].default_value = 0.025
            br.inputs["Scale"].default_value = 1.0
        br.inputs["Bias"].default_value = 0.0
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
        nt.links.new(br.outputs["Color"], sock(mix, "A", "RGBA"))
        gr = nt.nodes.new("ShaderNodeMapRange")
        gr.inputs["To Min"].default_value = 0.88
        gr.inputs["To Max"].default_value = 1.08
        nt.links.new(noise.outputs["Fac"], gr.inputs["Value"])
        comb = nt.nodes.new("ShaderNodeCombineColor")
        for ch in ("Red", "Green", "Blue"):
            nt.links.new(gr.outputs["Result"], comb.inputs[ch])
        nt.links.new(comb.outputs["Color"], sock(mix, "B", "RGBA"))
        mix.inputs[0].default_value = 1.0
        nt.links.new(sock(mix, "Result", "RGBA", True), col_in)
    else:   # "flat" with soft noise (carpets, trims)
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].color = lin(a)
        ramp.color_ramp.elements[1].color = lin(b)
        nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], col_in)
    if glow:
        vor = nt.nodes.new("ShaderNodeTexVoronoi")
        vor.feature = "DISTANCE_TO_EDGE"
        vor.inputs["Scale"].default_value = 2.2
        nt.links.new(mp.outputs["Vector"], vor.inputs["Vector"])
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.0
        mr.inputs["From Max"].default_value = 0.035
        mr.inputs["To Min"].default_value = 1.0
        mr.inputs["To Max"].default_value = 0.0
        nt.links.new(vor.outputs["Distance"], mr.inputs["Value"])
        gm = nt.nodes.new("ShaderNodeMix")
        gm.data_type = "RGBA"
        nt.links.new(mr.outputs["Result"], gm.inputs[0])
        sock(gm, "A", "RGBA").default_value = (0, 0, 0, 1)
        sock(gm, "B", "RGBA").default_value = lin(glow)
        nt.links.new(sock(gm, "Result", "RGBA", True), glow_in)
    return m


# --- Geometry helpers ----------------------------------------------------------------

def root_of(o):
    while o.parent:
        o = o.parent
    return o


def descend(o):
    r = [o]
    for c in o.children:
        r += descend(c)
    return r


def world_bb(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs if o.type == "MESH" for c in o.bound_box]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


ROOTS = [o for o in bpy.data.objects if o.parent is None and o.type in ("MESH", "EMPTY")]


def cluster(seed_names, margin=0.1, big=3.0):
    """Seed objects plus every smaller object standing on / in them (items on a
    table, a candle on a crate, the pedestal under a basin)."""
    seeds = []
    for n in seed_names:
        seeds += descend(bpy.data.objects[n])
    mn, mx = world_bb(seeds)
    out = list(seeds)
    for r in ROOTS:
        if r in seeds:
            continue
        objs = descend(r)
        if not any(o.type == "MESH" for o in objs):
            continue
        a, b = world_bb(objs)
        c = (a + b) / 2
        if max(b.x - a.x, b.y - a.y) > big or a.z > mx.z + 0.6:
            continue      # too big, or hanging on the wall above
        if mn.x - margin <= c.x <= mx.x + margin and mn.y - margin <= c.y <= mx.y + margin:
            out += objs
    return out


def instance(objs, M, tint, hsv=None):
    made = []
    for o in objs:
        if o.type != "MESH":
            continue
        c = o.copy()
        c.parent = None
        sc.collection.objects.link(c)
        c.matrix_world = M @ o.matrix_world
        c.hide_render = False
        for i, s in enumerate(c.material_slots):
            src = o.material_slots[i].material if i < len(o.material_slots) else None
            s.link = "OBJECT"
            s.material = cel_from(src, tint, hsv)
        made.append(c)
    return made


def stone_pedestal(width, height):
    """A plain carved stone block (columns texture) for things that need a stand."""
    me = bpy.data.meshes.new("pedestal")
    h = width / 2
    v = [(-h, -h, 0), (h, -h, 0), (h, h, 0), (-h, h, 0), (-h, -h, height), (h, -h, height), (h, h, height), (-h, h, height)]
    me.from_pydata(v, [], [(0, 1, 5, 4), (1, 2, 6, 5), (4, 5, 6, 7), (2, 3, 7, 6), (3, 0, 4, 7), (0, 3, 2, 1)])
    uv = me.uv_layers.new()
    for poly in me.polygons:
        for li, loop in enumerate(poly.loop_indices):
            uv.data[loop].uv = [(0.05, 0.05), (0.3, 0.05), (0.3, 0.4), (0.05, 0.4)][li]
    ob = bpy.data.objects.new("pedestal", me)
    sc.collection.objects.link(ob)
    ob.data.materials.append(cel_from(bpy.data.materials.get("columns"), "#b4aac6"))
    ob.hide_render = False
    return ob


def px_frame(made, pad=4):
    xs, ys = [], []
    for ob in made:
        for c in ob.bound_box:
            p = ob.matrix_world @ Vector(c)
            xs.append(p.dot(RIGHT) * K4)
            ys.append(-p.dot(UP) * K4)
    xs += [-32 * SS, 32 * SS]           # always include the whole tile diamond
    ys += [-16 * SS, 16 * SS]
    x0 = int(math.floor((min(xs) - pad * SS) / SS)) * SS
    y0 = int(math.floor((min(ys) - pad * SS) / SS)) * SS
    x1 = int(math.ceil((max(xs) + pad * SS) / SS)) * SS
    y1 = int(math.ceil((max(ys) + pad * SS) / SS)) * SS
    return x0, y0, x1, y1


def render(path, x0, y0, x1, y1):
    wpx, hpx = x1 - x0, y1 - y0
    cx, cy = (x0 + x1) / 2 / K4, (y0 + y1) / 2 / K4
    CAM.location = RIGHT * cx - UP * cy - FWD * 80.0
    CAM.data.type = "ORTHO"
    CAM.data.ortho_scale = max(wpx, hpx) / K4
    CAM.data.clip_start, CAM.data.clip_end = 0.1, 300.0
    sc.render.resolution_x, sc.render.resolution_y = wpx, hpx
    sc.render.resolution_percentage = 100
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def load_rgba(path):
    img = bpy.data.images.load(path)
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1].copy()   # row 0 = top
    bpy.data.images.remove(img)
    os.remove(path)
    return a


def save_rgba(a, path):
    h, w = a.shape[:2]
    im = bpy.data.images.new(os.path.basename(path), w, h, alpha=True)
    im.pixels[:] = a[::-1].ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def downsample(a, mask=None):
    h, w = a.shape[0] // SS, a.shape[1] // SS
    al = a[..., 3].reshape(h, SS, w, SS).mean(axis=(1, 3))
    rgb = (a[..., :3] * a[..., 3:4]).reshape(h, SS, w, SS, 3).mean(axis=(1, 3)) / np.maximum(al, 1e-4)[..., None]
    m = (al >= 0.5) if mask is None else mask
    out = np.zeros((h, w, 4), np.float32)
    out[..., :3] = np.where(m[..., None], np.clip(rgb, 0, 1), 0)
    out[..., 3] = m.astype(np.float32)
    return out


def clear(made):
    for ob in made:
        bpy.data.objects.remove(ob)


def capture(name, made, frame=None, mask_fn=None):
    x0, y0, x1, y1 = frame or px_frame(made)
    tmp = os.path.join(OUT, name + "_4x.png")
    render(tmp, x0, y0, x1, y1)
    a = load_rgba(tmp)
    mask = None
    if mask_fn is not None:
        h, w = a.shape[0] // SS, a.shape[1] // SS
        yy, xx = np.mgrid[0:h, 0:w]
        mask = mask_fn(xx + 0.5 + x0 // SS, yy + 0.5 + y0 // SS)
    out = downsample(a, mask)
    save_rgba(out, os.path.join(OUT, name + ".png"))
    clear(made)
    return {"sprite": f"interior/{name}.png", "anchor": [-x0 // SS, -y0 // SS], "size": [(x1 - x0) // SS, (y1 - y0) // SS]}


# --- Furniture ---------------------------------------------------------------------

FIT = 1.9      # widest footprint after scaling, in units (0.95 tile)

WOOD = (0.0, 0.0, 1.15, "#b9824f")   # purple palette cells -> warm wood
IRON = (0.0, 0.12, 0.5, None)        # -> dark cast iron
FURNITURE = [
    # id, kit, objects (seed names), cluster?, scale, rotations, hsv recolour, extra [(name, offset, rot)]
    ("bed", "home", ["Single Bed_13"], False, 1.35, [0, 90], None, []),
    ("bed_striped", "home", ["Single Bed_12"], False, 1.35, [0, 90], None, []),
    ("wardrobe", "home", ["Wardrobe_62"], False, 1.2, [0, 90], None, []),
    ("dresser", "home", ["Wardrobe_13"], False, 1.4, [0, 90], None, []),
    ("cabinet", "home", ["Wardrobe_43"], False, 1.4, [0, 90], None, []),
    ("round_table", "home", ["Table_1"], False, 1.35, [0], WOOD, [("Cofe Pot_1", (0.15, 0.05, None), 0), ("Juice Cup_1", (-0.2, -0.1, None), 0)]),
    ("chair", "home", ["Chair_1"], False, 1.35, [0], WOOD, []),
    ("stove", "home", ["Cooker_1"], False, 1.3, [0, 90], IRON, [("Kitchen Pot_2", (-0.15, 0.0, None), 0), ("Pan_7", (0.18, 0.0, None), 30)]),
    ("bread_table", "home", ["tableSmall"], False, 0.65, [0, 90], None, []),   # bread added below
    ("long_table", "dungeon", ["tebleLarge"], True, 0.65, [0, 90], None, []),
    ("potion_table", "dungeon", ["tableSmall"], True, 0.65, [0, 90], None, []),
    ("barrel", "dungeon", ["barrel"], False, 0.65, [0], None, []),
    ("crate", "dungeon", ["box"], True, 0.65, [0, 90], None, []),
    ("chest", "dungeon", ["chestBottom", "chestTop", "chestHinges"], False, 0.65, [0, 90], None, []),
    ("stool", "dungeon", ["Cube.047"], False, 0.65, [0], None, []),
    ("basin", "dungeon", ["Sphere", "Sphere.001"], False, 0.75, [0], None, []),   # on a pedestal
]

catalogue = {}


def top_z(objs):
    return world_bb(objs)[1].z


for fid, kit, seeds, clus, scale, rots, hsv, extra in FURNITURE:
    tint = hsv[3] if hsv else None
    hsv = hsv[:3] if hsv else None
    if fid == "bread_table":
        objs = []
        for n in seeds:
            objs += descend(bpy.data.objects[n])
        extra = [("Bread_2 Small", (-0.25, 0.1, None), 0), ("Cake Maker_1", (0.3, -0.05, None), 0),
                 ("Bread_2 Small", (0.05, -0.2, None), 50)]
    elif clus:
        objs = cluster(seeds)
    else:
        objs = []
        for n in seeds:
            objs += descend(bpy.data.objects[n])
    mn, mx = world_bb(objs)
    base = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
    s = min(scale, FIT / max(mx.x - mn.x, mx.y - mn.y))
    tz = (mx.z - mn.z) * s
    for ri, rot in enumerate(rots):
        R = Matrix.Rotation(math.radians(rot), 4, "Z")
        M = R @ Matrix.Diagonal(Vector((s, s, s, 1))) @ Matrix.Translation(-base)
        made = instance(objs, M, tint, hsv)
        if fid == "basin":
            ped_h = 0.75
            for ob in made:
                ob.location.z += ped_h
            made.append(stone_pedestal((mx.x - mn.x) * s * 0.8, ped_h))
        for en, off, erot in extra:
            eo = descend(bpy.data.objects[en])
            emn, emx = world_bb(eo)
            eb = Vector(((emn.x + emx.x) / 2, (emn.y + emx.y) / 2, emn.z))
            # small items are scaled with the furniture pack (1 unit = 1 m) and put on top
            es = 1.35 if kit == "home" else s
            dz = off[2] if off[2] is not None else tz
            Me = R @ Matrix.Translation(Vector((off[0], off[1], dz))) @ Matrix.Rotation(math.radians(erot), 4, "Z") @ Matrix.Diagonal(Vector((es, es, es, 1))) @ Matrix.Translation(-eb)
            made += instance(eo, Me, tint, hsv)
        e = capture(f"{fid}_{ri}", made)
        e.update({"kit": kit, "rot": rot})
        catalogue.setdefault(fid, []).append(e)
    print("furniture", fid, "scale", round(s, 2))

# Door in its frame, along X (doors in the front-left wall) and along Y.
door_objs = descend(bpy.data.objects["Door_18"]) + descend(bpy.data.objects["Door Stand_1"])
mn, mx = world_bb(door_objs)
base = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
ds = 1.7 / (mx.x - mx.x + (mx.x - mn.x))
for facing, rot in (("x", 0), ("y", 90)):
    M = Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Diagonal(Vector((ds, ds, ds, 1))) @ Matrix.Translation(-base)
    e = capture(f"door_{facing}", instance(door_objs, M, None))
    e.update({"kit": "door", "facing": facing})
    catalogue[f"door_{facing}"] = [e]
print("doors", round(ds, 2))


# --- Floor tiles -----------------------------------------------------------------------

def plane(size=2.08):
    me = bpy.data.meshes.new("tileplane")
    h = size / 2
    me.from_pydata([(-h, -h, 0), (h, -h, 0), (h, h, 0), (-h, h, 0)], [], [(0, 1, 2, 3)])
    me.uv_layers.new()
    ob = bpy.data.objects.new("tileplane", me)
    sc.collection.objects.link(ob)
    return ob


def diamond(px, py):
    return (np.abs(px) / 32.0 + np.abs(py) / 16.0) <= 1.0


FLOORS = {
    "wood_floor": [("planks", "#9a6b43", "#a8784c", "#3a2618", 1.0, None, 0.0),
                   ("planks", "#a3714a", "#93653f", "#3a2618", 1.0, None, 0.5)],
    "hall_floor": [("parquet", "#c79a68", "#b8895a", "#5a3a22", 1.0, None, 0.0),
                   ("parquet", "#bf9161", "#cfa572", "#5a3a22", 1.0, None, 0.5)],
    "stage": [("planks", "#b07a2e", "#c08a38", "#4a2e12", 1.0, None, 0.0)],
    "carpet": [("flat", "#7c2f40", "#8f3a4c", None, 2.0, None, 0.0)],
    "stone_floor": [("flagstone", "#8a8580", "#97918a", "#4a4642", 1.0, None, 0.0),
                    ("flagstone", "#928c86", "#837e79", "#4a4642", 1.0, None, 0.25)],
    "dungeon_floor": [("flagstone", "#5e5868", "#6a6373", "#2e2a35", 1.0, None, 0.0),
                      ("flagstone", "#655f6e", "#58525f", "#2e2a35", 1.0, None, 0.25)],
    "rune_floor": [("flagstone", "#4d3f6e", "#56477a", "#241c36", 1.0, "#9b7bff", 0.0)],
}
tiles = {}
for tid, variants in FLOORS.items():
    tiles[tid] = []
    for vi, (kind, a, b, c, scl, glow, shift) in enumerate(variants):
        ob = plane()
        ob.hide_render = False
        mat = cel_proc(f"floor_{tid}_{vi}", kind, a, b, c, scl, glow)
        ob.data.materials.append(mat)
        ob.location.x = shift          # shifts the pattern (object coords move with it) ...
        ob.location.x = 0.0            # ... but the tile stays centred
        if shift:
            mp = next(n for n in mat.node_tree.nodes if n.type == "MAPPING")
            mp.inputs["Location"].default_value = (shift, shift * 0.5, 0)
        if kind == "parquet":
            ob.rotation_euler.z = math.radians(90 * vi)
        e = capture(f"floor_{tid}_{vi}", [ob], frame=(-32 * SS, -16 * SS, 32 * SS, 16 * SS), mask_fn=diamond)
        tiles[tid].append(e["sprite"])
print("floors", list(tiles))


# --- Wall blocks ---------------------------------------------------------------------
WALLS_MAT = bpy.data.materials.get("walls")
COLUMNS_MAT = bpy.data.materials.get("columns")
TABLE_MAT = bpy.data.materials.get("table")
# Panel regions of the dungeon wall atlas (u0, v0, u1, v1).
PANELS = {
    "plain_a": (0.292, 0.018, 0.55, 0.322),
    "plain_b": (0.569, 0.018, 0.827, 0.322),
    "arch": (0.292, 0.672, 0.55, 0.985),
    "arch_small": (0.012, 0.34, 0.27, 0.654),
    "marks": (0.012, 0.672, 0.27, 0.985),
}


def box_mesh(name, w, d, hgt, side_uv, top_mat_index=1):
    """A 2x2 tile block: faces +X and -Y (the two the camera sees) carry the
    panel UVs; the top is material 1."""
    me = bpy.data.meshes.new(name)
    hw, hd = w / 2, d / 2
    v = [(-hw, -hd, 0), (hw, -hd, 0), (hw, hd, 0), (-hw, hd, 0),
         (-hw, -hd, hgt), (hw, -hd, hgt), (hw, hd, hgt), (-hw, hd, hgt)]
    f = [(0, 1, 5, 4),   # -Y  (game +y face, left-front)
         (1, 2, 6, 5),   # +X  (game +x face, right-front)
         (4, 5, 6, 7),   # top
         (2, 3, 7, 6), (3, 0, 4, 7), (0, 3, 2, 1)]
    me.from_pydata(v, [], f)
    uv = me.uv_layers.new()
    u0, v0, u1, v1 = side_uv
    for pi, poly in enumerate(me.polygons):
        poly.material_index = 1 if pi == 2 else 0
        corners = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)] if pi in (0, 1) else [(0.01, 0.01), (0.2, 0.01), (0.2, 0.2), (0.01, 0.2)]
        for li, loop in enumerate(poly.loop_indices):
            uv.data[loop].uv = corners[li]
    ob = bpy.data.objects.new(name, me)
    sc.collection.objects.link(ob)
    return ob


WALL_H = 2.8         # units -> about 55 px, like the old wall blocks
LOW_H = 0.42


def wall_block(name, panel, wall_tint, cap_src, cap_tint, hgt, trim=None):
    ob = box_mesh(name, 2.0, 2.0, hgt, PANELS[panel])
    ob.data.materials.append(cel_from(WALLS_MAT, wall_tint))
    ob.data.materials.append(cap_src if isinstance(cap_src, bpy.types.Material) and cap_src.name.startswith("cap_") else cel_from(cap_src, cap_tint))
    ob.hide_render = False
    made = [ob]
    if trim:
        # wooden skirting board along the two visible faces
        tb = box_mesh(name + "_trim", 2.04, 2.04, 0.32, (0.05, 0.05, 0.4, 0.2))
        tb.data.materials.append(cel_from(TABLE_MAT, trim))
        tb.data.materials.append(cel_from(TABLE_MAT, trim))
        tb.hide_render = False
        made.append(tb)
    hpx = int(math.ceil(hgt * Z_PX)) + 2
    frame = (-32 * SS, (-16 - hpx) * SS, 32 * SS, 16 * SS)
    return capture(name, made, frame=frame)


WALLS = {
    # tile id: (variants [(panel)], wall tint, cap material, cap tint, trim tint)
    "wall": (["plain_a", "plain_b"], "#e9d9b8", cel_proc("cap_wood", "flat", "#7a4e30", "#8a5a38", scale=3.0), None, "#a3754f"),
    "wall_dark": (["plain_a", "arch", "plain_b", "arch_small"], "#9d93b4", COLUMNS_MAT, "#8a80a6", None),
}
for tid, (panels, wt, capm, capt, trim) in WALLS.items():
    tiles[tid] = []
    for vi, panel in enumerate(panels):
        e = wall_block(f"wall_{tid}_{vi}", panel, wt, capm, capt, WALL_H, trim)
        tiles[tid].append(e["sprite"])
    e = wall_block(f"wall_{tid}_low", "plain_a", wt, capm, capt, LOW_H, None)
    tiles[tid + "_low"] = [e["sprite"]]
print("walls", list(tiles))

doc = {"_doc": "Generated by tools/blender/build_interiors.py. Furniture: anchor = sprite pixel of the tile centre under the piece; one entry per rotation. Tiles: floor diamonds (64x32) and wall blocks (bottom-aligned), one image per variant.",
       "furniture": catalogue, "tiles": tiles}
with open(os.path.join(PROJECT, "data", "interiors.json"), "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=1)
print("wrote interiors.json", len(catalogue), "furniture,", len(tiles), "tile sets")
