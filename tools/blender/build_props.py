"""Renders tree and street-lamp sprites for the game from IsometricTemp3.blend.

    blender -b --disable-autoexec IsometricTemp3.blend --python tools/blender/build_props.py -- <project_dir>

Trees: every low-poly tree (trunk object + canopy children) is rendered in two
rotations. Canopies are rendered light grey so the game can tint each tree its
own colour. Branchy trunks are also rendered alone as dead trees. The street
lamp is rendered in two facings. Each sprite gets a data image:
  R = canopy (tint + wind sway), G = faces pointing up (snow), B = lamp glass (glow).
Writes assets/props/*.png and data/props.json.
"""
import bpy, sys, os, json, math
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:]
PROJECT = ARGS[0]
SS = 4
PX_PER_UNIT = 64.0 / (2.0 * math.sqrt(2.0))
K4 = PX_PER_UNIT * SS
OUT = os.path.join(PROJECT, "assets", "props")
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
if sc.world and sc.world.node_tree and sc.world.node_tree.nodes.get("Background"):
    bg = sc.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.06, 0.065, 0.08, 1.0)
    bg.inputs["Strength"].default_value = 1.0
sun = bpy.data.objects.new("PropSun", bpy.data.lights.new("PropSun", "SUN"))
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


def cel(name, hexcol, emit=0.0):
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
    e[0].position, e[0].color = 0.0, (0.5, 0.53, 0.64, 1)
    e[1].position, e[1].color = 0.2, (0.8, 0.8, 0.83, 1)
    n = e.new(0.62)
    n.color = (1.05, 1.02, 0.97, 1)
    rgb = nt.nodes.new("ShaderNodeRGB")
    rgb.outputs[0].default_value = lin(hexcol)
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type, mul.blend_type = "RGBA", "MULTIPLY"
    mul.inputs[0].default_value = 1.0
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = 1.0 + emit
    nt.links.new(diff.outputs["BSDF"], s2r.inputs["Shader"])
    nt.links.new(s2r.outputs["Color"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], sock(mul, "A", "RGBA"))
    nt.links.new(rgb.outputs[0], sock(mul, "B", "RGBA"))
    nt.links.new(sock(mul, "Result", "RGBA", True), em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m


def data_mat(name, r, b):
    """Emission (r, up-facing, b): up-facing from the world normal's Z."""
    m = bpy.data.materials.new(name)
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
    comb.inputs["Red"].default_value = r
    comb.inputs["Blue"].default_value = b
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(geo.outputs["Normal"], sep.inputs["Vector"])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], comb.inputs["Green"])
    nt.links.new(comb.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return m


TRUNK = cel("PropTrunk", "#5b4030")
CANOPY = cel("PropCanopy", "#e4e4e0")          # tinted per tree in the game
DEAD = cel("PropDead", "#4a4150")
LAMP_METAL = cel("LampMetal", "#2b2b33")
LAMP_WOOD = cel("LampWood", "#6b4528")
LAMP_GLASS = cel("LampGlass", "#fff0c4", emit=0.4)
D_TRUNK, D_CANOPY, D_GLASS = data_mat("DTrunk", 0, 0), data_mat("DCanopy", 1, 0), data_mat("DGlass", 0, 1)


def descend(o):
    r = [o]
    for c in o.children:
        r += descend(c)
    return r


def world_bb(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs if o.type == "MESH" for c in o.bound_box]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


def instance(objs, M):
    """Unparented copies of objs with M applied to their world transform."""
    made = []
    for o in objs:
        if o.type != "MESH":
            continue
        c = o.copy()
        c.parent = None
        sc.collection.objects.link(c)
        c.matrix_world = M @ o.matrix_world
        c.hide_render = False
        made.append(c)
    return made


def frame(made):
    xs, ys = [], []
    for ob in made:
        for c in ob.bound_box:
            p = ob.matrix_world @ Vector(c)
            p.z = max(p.z, 0.0)
            xs.append(p.dot(RIGHT) * K4)
            ys.append(-p.dot(UP) * K4)
    pad = 6 * SS
    x0 = int(math.floor((min(xs) - pad) / SS)) * SS
    y0 = int(math.floor((min(ys) - pad) / SS)) * SS
    x1 = int(math.ceil((max(xs) + pad) / SS)) * SS
    y1 = int(math.ceil((max(ys) + pad) / SS)) * SS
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


def downsample(src, dst, mask=None, keep_rgb=False):
    img = bpy.data.images.load(src)
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(img)
    hw, hh = w // SS, h // SS
    al = a[..., 3].reshape(hh, SS, hw, SS).mean(axis=(1, 3))
    if keep_rgb:
        rgb = a[..., :3].reshape(hh, SS, hw, SS, 3).mean(axis=(1, 3))
    else:
        rgb = (a[..., :3] * a[..., 3:4]).reshape(hh, SS, hw, SS, 3).mean(axis=(1, 3)) / np.maximum(al, 1e-4)[..., None]
    m = (al >= 0.5) if mask is None else mask
    out = np.zeros((hh, hw, 4), dtype=np.float32)
    out[..., :3] = np.where(m[..., None], np.clip(rgb, 0, 1), 0)
    out[..., 3] = m.astype(np.float32)
    im = bpy.data.images.new(os.path.basename(dst), hw, hh, alpha=True)
    im.pixels[:] = out.ravel()
    im.filepath_raw = dst
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    os.remove(src)
    return m


def capture(pid, made, colour_mats, data_mats):
    for ob in made:
        for s in ob.material_slots:
            s.link = "OBJECT"
            s.material = colour_mats[ob.name]
    x0, y0, x1, y1 = frame(made)
    base = os.path.join(OUT, pid)
    render(base + "_4x.png", x0, y0, x1, y1)
    mask = downsample(base + "_4x.png", base + ".png")
    for ob in made:
        for s in ob.material_slots:
            s.material = data_mats[ob.name]
    render(base + "_data_4x.png", x0, y0, x1, y1)
    downsample(base + "_data_4x.png", base + "_data.png", mask, keep_rgb=True)
    for ob in made:
        bpy.data.objects.remove(ob)
    return {"id": pid, "sprite": f"props/{pid}.png", "data": f"props/{pid}_data.png",
            "anchor": [-x0 // SS, -y0 // SS], "size": [(x1 - x0) // SS, (y1 - y0) // SS]}


result = {"trees": [], "dead_trees": [], "lamps": []}
MAX_SPREAD = 5.0      # widest canopy, in world units (2.5 tiles)
roots = [o for o in bpy.data.objects if o.parent is None and o.type == "MESH" and o.location.x > 100 and o.name != "Cube.099"]
roots.sort(key=lambda o: (round(o.location.x), -o.location.y))
for ti, root in enumerate(roots):
    objs = descend(root)
    tmn, tmx = world_bb([root])
    base = Vector(((tmn.x + tmx.x) / 2, (tmn.y + tmx.y) / 2, tmn.z))
    mn, mx = world_bb(objs)
    spread = max(mx.x - mn.x, mx.y - mn.y)
    s = min(1.0, MAX_SPREAD / spread)
    height_px = (mx.z - mn.z) * s * PX_PER_UNIT * math.cos(math.radians(30))
    for ri, rot in enumerate((0.0, 137.0)):
        M = Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Diagonal(Vector((s, s, s, 1))) @ Matrix.Translation(-base)
        made = instance(objs, M)
        cm = {c.name: (TRUNK if c.name.startswith(("Cube", "Cylinder")) else CANOPY) for c in made}
        dm = {c.name: (D_TRUNK if c.name.startswith(("Cube", "Cylinder")) else D_CANOPY) for c in made}
        e = capture(f"tree_{ti:02d}_{ri}", made, cm, dm)
        e["height_px"] = round(height_px)
        result["trees"].append(e)
        # Branchy trunks make good dead trees.
        if root.name.startswith("Cube") and len(root.data.vertices) > 120 and ri == 0:
            made = instance([root], M)
            e = capture(f"dead_{ti:02d}", made, {c.name: DEAD for c in made}, {c.name: D_TRUNK for c in made})
            e["height_px"] = round((tmx.z - tmn.z) * s * PX_PER_UNIT * math.cos(math.radians(30)))
            result["dead_trees"].append(e)
    print(f"tree {ti} {root.name} scale {s:.2f} height {height_px:.0f}px")

# Street lamp: base at the post foot, scaled to ~70 px; the lantern arm faces
# +X (down-right) in facing "x" and -Y (down-left) in facing "y".
lamp = descend(bpy.data.objects["Lamp"])
lmn, lmx = world_bb(lamp)
post = bpy.data.objects["Object_5"]
pmn, pmx = world_bb([post])
lbase = Vector((0.0, 0.0, lmn.z))   # post stands at the origin
ls = 3.6 / (lmx.z - lmn.z)
for facing, rot in (("x", 0.0), ("y", -90.0)):
    M = Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Diagonal(Vector((ls, ls, ls, 1))) @ Matrix.Translation(-lbase)
    made = instance(lamp, M)
    names = {c.name: c for c in made}
    cm, dm = {}, {}
    for c in made:
        mat = c.material_slots[0].material.name if c.material_slots and c.material_slots[0].material else ""
        if mat == "Material.005":
            cm[c.name], dm[c.name] = LAMP_GLASS, D_GLASS
        elif mat == "Material.003":
            cm[c.name], dm[c.name] = LAMP_WOOD, D_TRUNK
        else:
            cm[c.name], dm[c.name] = LAMP_METAL, D_TRUNK
    # Per-slot materials (the lantern mixes metal and glass in one mesh).
    for c in made:
        for s in c.material_slots:
            s.link = "OBJECT"
    e = None
    x0, y0, x1, y1 = frame(made)
    base = os.path.join(OUT, f"lamp_{facing}")
    for c in made:
        for i, s in enumerate(c.material_slots):
            src = c.data.materials[i].name if i < len(c.data.materials) and c.data.materials[i] else ""
            s.material = LAMP_GLASS if src == "Material.005" else (LAMP_WOOD if src == "Material.003" else LAMP_METAL)
    render(base + "_4x.png", x0, y0, x1, y1)
    mask = downsample(base + "_4x.png", base + ".png")
    for c in made:
        for i, s in enumerate(c.material_slots):
            src = c.data.materials[i].name if i < len(c.data.materials) and c.data.materials[i] else ""
            s.material = D_GLASS if src == "Material.005" else D_TRUNK
    render(base + "_data_4x.png", x0, y0, x1, y1)
    downsample(base + "_data_4x.png", base + "_data.png", mask, keep_rgb=True)
    # Where the lantern hangs (for the light pool), relative to the post, in tiles.
    glass = [c for c in made if any((m and m.name == "Material.005") for m in c.data.materials)]
    gmn, gmx = world_bb(glass or made)
    gc = (gmn + gmx) / 2
    for c in made:
        bpy.data.objects.remove(c)
    result["lamps"].append({"id": f"lamp_{facing}", "facing": facing, "sprite": f"props/lamp_{facing}.png",
                            "data": f"props/lamp_{facing}_data.png", "anchor": [-x0 // SS, -y0 // SS],
                            "size": [(x1 - x0) // SS, (y1 - y0) // SS],
                            "light_offset": [round(gc.x / 2.0, 3), round(-gc.y / 2.0, 3)]})
    print("lamp", facing)

doc = {"_doc": "Generated by tools/blender/build_props.py. anchor = sprite pixel of the prop's ground point."}
doc.update(result)
with open(os.path.join(PROJECT, "data", "props.json"), "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=1)
print("wrote props.json", len(result["trees"]), "trees", len(result["dead_trees"]), "dead", len(result["lamps"]), "lamps")
