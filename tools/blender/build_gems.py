"""Renders the gems, the magic bottle and the ribbon bow from IsometricSetup.blend
(the version holding Bow, Bottle and the 18 gem cuts) as UI icons.

    blender -b --disable-autoexec <abs>/IsometricSetup.blend --python tools/blender/build_gems.py -- <project_dir>

Materials are built here, not taken from the file (its gem / bottle materials
are plain grey placeholders):

* gem:    flat facets, each lit by a stylised environment lookup on its
          reflection vector (a mosaic of dark / mid / light / sparkle facets),
          a glowing core that fades towards the girdle and white glints.
* glass:  see-through, a fresnel rim and a hard specular glint.
* liquid: generated inside the bottle's bulb (a shrunken, bisected copy of the
          glass), glowing brighter towards the surface, with star specks.
* orb:    the bead floating in the liquid, emissive with a hot core.
* silk:   cel shaded with a pale satin highlight band.
* metal:  the shared cel ramp (iso_render.Stage.cel).

Icons are 96 x 96 like build_icons.py. Glass stays partly transparent in the
final PNG (a second, opaque pass gives the silhouette). Outputs:

* item icons at the items' own paths (assets/items/<id>.png);
* a sprite of every gem cut in its own colour (assets/icons/lib/gem_*.png)
  and of the bow / bottle colourways;
* entries merged into data/icon_library.json.
"""
import bpy, bmesh, sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from mathutils import Vector, Matrix
import iso_render as ir

PROJECT = sys.argv[sys.argv.index("--") + 1]
SIZE = 96
PAD = 5

st = ir.Stage(sun_energy=3.4)
sc = st.sc
try:
    sc.eevee.taa_render_samples = 64
except Exception:
    pass
RAMP = ((0.62, 0.6, 0.7), (0.86, 0.85, 0.88), (1.08, 1.05, 1.0))
# Light direction (towards the light): the stage sun shines along (0.6, 1, -1.6).
L = -Vector((0.6, 1.0, -1.6)).normalized()
VIEW = -st.FWD
HALF = (L + VIEW).normalized()
lin = ir.lin


# --- node building -----------------------------------------------------------

class NB:
    def __init__(self, name):
        self.m = bpy.data.materials.new(name)
        self.m.use_nodes = True
        self.nt = self.m.node_tree
        self.nt.nodes.clear()
        self.out = self.n("ShaderNodeOutputMaterial")

    def n(self, kind, **props):
        node = self.nt.nodes.new(kind)
        for k, v in props.items():
            setattr(node, k, v)
        return node

    def link(self, a, b):
        self.nt.links.new(a, b)

    def math(self, op, a, b=None, clamp=False):
        return st._math(self.nt, op, a, b, clamp)

    def mix(self, blend, a, b, fac=1.0):
        return st._mix(self.nt, blend, a, b, fac)

    def lerp(self, a, b, t):
        return self.mix("MIX", a, b, t)

    def ramp(self, fac, stops):
        r = self.n("ShaderNodeValToRGB")
        r.color_ramp.interpolation = "CONSTANT"
        e = r.color_ramp.elements
        e[0].position, e[0].color = stops[0][0], lin(stops[0][1])
        e[1].position, e[1].color = stops[1][0], lin(stops[1][1])
        for p, c in stops[2:]:
            x = e.new(p)
            x.color = lin(c)
        self.link(fac, r.inputs["Fac"])
        return r.outputs["Color"]

    def dot(self, vec_socket, const):
        d = self.n("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        self.link(vec_socket, d.inputs[0])
        d.inputs[1].default_value = tuple(const)
        return d.outputs["Value"]

    def layer(self, blend):
        lw = self.n("ShaderNodeLayerWeight")
        lw.inputs["Blend"].default_value = blend
        return lw.outputs["Fresnel"], lw.outputs["Facing"]

    def emit(self, col, alpha=None):
        em = self.n("ShaderNodeEmission")
        if isinstance(col, tuple):
            em.inputs["Color"].default_value = col
        else:
            self.link(col, em.inputs["Color"])
        sh = em.outputs[0]
        if alpha is not None:
            tr = self.n("ShaderNodeBsdfTransparent")
            mx = self.n("ShaderNodeMixShader")
            if isinstance(alpha, float):
                mx.inputs[0].default_value = alpha
            else:
                self.link(alpha, mx.inputs[0])
            self.link(tr.outputs[0], mx.inputs[1])
            self.link(sh, mx.inputs[2])
            sh = mx.outputs[0]
        self.link(sh, self.out.inputs["Surface"])
        return self.m


def colour(h, k=1.0):
    c = lin(h)
    return (c[0] * k, c[1] * k, c[2] * k, 1.0)


# --- materials ---------------------------------------------------------------

GEMS = {
    #            deep       mid        light      pale       glow
    "ruby":     ("#4a0820", "#a8173a", "#ec4865", "#ffb3bd", "#ff3d64"),
    "emerald":  ("#08321f", "#16804c", "#45d685", "#c4ffde", "#3dff96"),
    "sapphire": ("#0b1450", "#2141b8", "#4b86ff", "#cde0ff", "#5a9cff"),
    "topaz":    ("#4d2a06", "#b86f0f", "#ffbd38", "#fff0b5", "#ffc847"),
    "rose":     ("#4d1640", "#b5508a", "#ff94c8", "#ffe1f0", "#ff8cc6"),
    "diamond":  ("#2e3a58", "#7489b3", "#b8cbef", "#e6eeff", "#cfe3ff"),
    "amethyst": ("#260f4f", "#6334bd", "#ad85ff", "#efe3ff", "#a77cff"),
    "aqua":     ("#0a3640", "#1a8796", "#55ddd9", "#d4fffa", "#5ff0ff"),
}
SRC_GEM = {"Gem_Ruby": "ruby", "Gem_Emerald": "emerald", "Gem_Saphir": "sapphire", "Gem_Topaze": "topaz",
           "Gem_Diamond_Rose": "rose", "Gem_Diamond": "diamond"}
_mats = {}


def gem_mat(pal, glow=0.55, env_scale=2.3, seed=(0.0, 0.0, 0.0)):
    key = ("gem", pal, glow, env_scale, seed)
    if key in _mats:
        return _mats[key]
    deep, mid, light, pale, gl = GEMS[pal]
    b = NB("Gem_" + pal)
    geo = b.n("ShaderNodeNewGeometry")
    tc = b.n("ShaderNodeTexCoord")
    # Facet light: flat normal against the light.
    dl = b.math("ADD", b.math("MULTIPLY", b.dot(geo.outputs["Normal"], L), 0.5), 0.5)
    # Stylised environment: noise looked up by the reflection vector, so every
    # flat facet gets one value and neighbouring facets differ.
    off = b.n("ShaderNodeVectorMath", operation="ADD")
    b.link(tc.outputs["Reflection"], off.inputs[0])
    off.inputs[1].default_value = seed
    nz = b.n("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = env_scale
    nz.inputs["Detail"].default_value = 0.0
    b.link(off.outputs[0], nz.inputs["Vector"])
    env = b.math("ADD", b.math("MULTIPLY", b.math("SUBTRACT", nz.outputs["Fac"], 0.5), 3.2), 0.5, clamp=True)
    _, facing = b.layer(0.5)
    f = b.math("ADD", b.math("MULTIPLY", dl, 0.42), b.math("MULTIPLY", env, 0.58))
    f = b.math("SUBTRACT", f, b.math("MULTIPLY", facing, 0.3), clamp=True)
    col = b.ramp(f, [(0.0, deep), (0.36, mid), (0.6, light), (0.82, pale), (0.94, "#ffffff")])
    # Glowing core: strongest on facets that face the viewer.
    core = b.math("POWER", b.math("SUBTRACT", 1.0, facing, clamp=True), 4.0)
    col = b.mix("ADD", col, colour(gl, glow * 0.25), core)
    # Specular glint on the facet nearest the half vector.
    g = b.math("GREATER_THAN", b.dot(geo.outputs["Normal"], HALF), 0.97)
    col = b.lerp(col, (1, 1, 1, 1), g)
    _mats[key] = b.emit(col)
    return _mats[key]


def glass_mat(body, rim, alpha=0.03):
    key = ("glass", body, rim, alpha)
    if key in _mats:
        return _mats[key]
    b = NB("MagicGlass")
    geo = b.n("ShaderNodeNewGeometry")
    fr, _ = b.layer(0.42)
    col = b.lerp(colour(body), colour(rim), fr)
    hl = b.dot(geo.outputs["Normal"], HALF)
    glint = b.math("GREATER_THAN", hl, 0.955)
    soft = b.math("GREATER_THAN", hl, 0.93)
    col = b.lerp(col, colour(rim, 1.2), b.math("MULTIPLY", soft, 0.5))
    col = b.lerp(col, (1, 1, 1, 1), glint)
    a = b.math("ADD", alpha, b.math("MULTIPLY", b.math("POWER", fr, 3.0), 0.42))
    a = b.math("MAXIMUM", a, b.math("MULTIPLY", soft, 0.35))
    a = b.math("MAXIMUM", a, glint, clamp=True)
    _mats[key] = b.emit(col, a)
    return _mats[key]


def liquid_mat(deep, bright, top, speck, zmin, zmax, alpha=0.72):
    key = ("liquid", deep, bright, top, speck, zmin, zmax, alpha)
    if key in _mats:
        return _mats[key]
    b = NB("MagicLiquid")
    geo = b.n("ShaderNodeNewGeometry")
    tc = b.n("ShaderNodeTexCoord")
    xyz = b.n("ShaderNodeSeparateXYZ")
    b.link(tc.outputs["Object"], xyz.inputs[0])
    h = b.math("DIVIDE", b.math("SUBTRACT", xyz.outputs["Z"], zmin), zmax - zmin, clamp=True)
    band = b.ramp(h, [(0.0, deep), (0.5, bright), (0.9, top)])
    col = b.lerp(colour(deep), band, 1.0)
    fr, _ = b.layer(0.3)
    col = b.lerp(col, colour(bright), b.math("MULTIPLY", b.math("POWER", fr, 2.0), 0.4))
    # The surface: a bright disc.
    nzc = b.n("ShaderNodeSeparateXYZ")
    b.link(geo.outputs["Normal"], nzc.inputs[0])
    cap = b.math("GREATER_THAN", b.math("ABSOLUTE", nzc.outputs["Z"]), 0.85)
    # The surface seen from above: the mid colour with a swirl of the top colour.
    sw = b.n("ShaderNodeTexNoise")
    sw.inputs["Scale"].default_value = 2.5
    b.link(tc.outputs["Object"], sw.inputs["Vector"])
    surf = b.ramp(sw.outputs["Fac"], [(0.0, bright), (0.58, top)])
    col = b.lerp(col, surf, cap)
    # Star specks drifting in the liquid.
    vo = b.n("ShaderNodeTexVoronoi")
    vo.inputs["Scale"].default_value = 5.0
    b.link(tc.outputs["Object"], vo.inputs["Vector"])
    sp = b.math("LESS_THAN", vo.outputs["Distance"], 0.11)
    col = b.lerp(col, colour(speck, 1.3), sp)
    _mats[key] = b.emit(col, alpha)
    return _mats[key]


def orb_mat(base, hot):
    key = ("orb", base, hot)
    if key in _mats:
        return _mats[key]
    b = NB("MagicOrb")
    fr, facing = b.layer(0.4)
    col = b.ramp(b.math("SUBTRACT", 1.0, facing), [(0.0, base), (0.45, hot), (0.8, "#ffffff")])
    _mats[key] = b.emit(col)
    return _mats[key]


def silk_mat(dark, mid, light, sheen):
    key = ("silk", dark, mid, light, sheen)
    if key in _mats:
        return _mats[key]
    b = NB("Silk")
    diff = b.n("ShaderNodeBsdfDiffuse")
    s2r = b.n("ShaderNodeShaderToRGB")
    b.link(diff.outputs[0], s2r.inputs[0])
    bw = b.n("ShaderNodeRGBToBW")
    b.link(s2r.outputs["Color"], bw.inputs[0])
    _, facing = b.layer(0.35)
    # Satin: a pale band where the cloth turns towards the light at a grazing angle.
    f = b.math("ADD", bw.outputs[0], b.math("MULTIPLY", b.math("SUBTRACT", 0.5, b.math("ABSOLUTE", b.math("SUBTRACT", facing, 0.45))), 0.25))
    col = b.ramp(f, [(0.0, dark), (0.12, mid), (0.42, light), (0.66, sheen)])
    _mats[key] = b.emit(col)
    return _mats[key]


MASK = None


def mask_mat():
    global MASK
    if MASK is None:
        b = NB("Mask")
        MASK = b.emit((1, 1, 1, 1))
    return MASK


def metal(hexc):
    return st.cel(None, tint=hexc, ramp=RAMP)


# --- scene pieces --------------------------------------------------------------

def bounds(objs, M=Matrix()):
    pts = [M @ o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


def instance(ob, M, mats):
    c = ob.copy()
    c.data = ob.data
    c.parent = None
    sc.collection.objects.link(c)
    c.matrix_world = M @ ob.matrix_world
    c.hide_render = False
    if not c.material_slots:
        c.data.materials.append(None)
    for i, s in enumerate(c.material_slots):
        s.link = "OBJECT"
        s.material = mats[i] if isinstance(mats, (list, tuple)) else mats
    return c


def facing_pose(ob, normal, toward=0.55, yaw=0.0):
    """Centre ob on the origin, spin it by yaw (deg) around Z, then turn its
    `normal` part of the way (0..1) from straight up to the camera."""
    mn, mx = bounds([ob])
    T = Matrix.Translation(-(mn + mx) / 2)
    Y = Matrix.Rotation(math.radians(yaw), 4, "Z")
    n = (Y.to_3x3() @ Vector(normal)).normalized()
    target = Vector((0, 0, 1)).lerp(VIEW, toward).normalized()
    R = n.rotation_difference(target).to_matrix().to_4x4()
    return R @ Y @ T


for o in bpy.data.objects:
    if o.type == "MESH" and o.name not in ("Bottle", "Bow"):
        for p in o.data.polygons:
            p.use_smooth = False          # crisp facets


# --- the magic bottle ------------------------------------------------------------

BOTTLE = bpy.data.objects["Bottle"]
SLOT = {m.name: i for i, m in enumerate(BOTTLE.data.materials)}
GLASS_SLOT = SLOT["blinn2SG"]


def make_liquid():
    """A copy of the glass shell, shrunk and cut at the fill line, capped."""
    bm = bmesh.new()
    bm.from_mesh(BOTTLE.data)
    bm.transform(BOTTLE.matrix_world)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != GLASS_SLOT], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    co = np.array([tuple(v.co) for v in bm.verts])
    r = np.hypot(co[:, 0], co[:, 1])
    zs = np.linspace(co[:, 2].min(), co[:, 2].max(), 25)
    prof = [r[(co[:, 2] >= a) & (co[:, 2] < b)].max(initial=0) for a, b in zip(zs[:-1], zs[1:])]
    iw = int(np.argmax(prof))
    zw = float((zs[iw] + zs[iw + 1]) / 2)
    fill = zw
    for i in range(iw, len(prof)):
        if prof[i] < 0.8 * prof[iw]:
            fill = float(zs[i])
            break
    zmin = float(co[:, 2].min())
    bmesh.ops.scale(bm, vec=(0.83, 0.83, 0.86), space=Matrix.Translation(-Vector((0, 0, zw))), verts=bm.verts)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, fill),
                           plane_no=(0, 0, 1), clear_outer=True)
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    me = bpy.data.meshes.new("Liquid")
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new("Liquid", me)
    sc.collection.objects.link(ob)
    ob.hide_render = True
    print("liquid: widest z %.2f, fill z %.2f, bottom %.2f" % (zw, fill, zmin))
    return ob, zmin, fill


LIQUID, LIQ_Z0, LIQ_Z1 = make_liquid()

BOTTLES = {
    # Pale moon-blue dew, silver cage, moonstone stopper.
    "starlight": dict(liquid=("#0f2f78", "#3f9cf0", "#a8e2ff", "#ffffff"), glass=("#4f86bf", "#a6dcff"),
                      orb=("#7fd0ff", "#e8fbff"), cage="#b9c3d8", chain="#d7deea", stopper="diamond",
                      inside=(0.10, 0.16, 0.30)),
    # Witchlight: violet, a brass cage and an amethyst stopper.
    "witchlight": dict(liquid=("#250a52", "#8a4cf0", "#dcb8ff", "#ffd6ff"), glass=("#7552a8", "#d2b2ff"),
                       orb=("#c08bff", "#fff0ff"), cage="#c9a86a", chain="#e6c98a", stopper="amethyst",
                      inside=(0.17, 0.09, 0.28)),
}


def bottle_parts(style):
    s = BOTTLES[style]
    mats = [None] * len(BOTTLE.data.materials)
    mats[SLOT["blinn6SG"]] = gem_mat(s["stopper"], glow=0.7)              # stopper bead
    mats[SLOT["blinn7SG"]] = metal(s["chain"])                            # chain
    mats[SLOT["blinn4SG"]] = orb_mat(*s["orb"])                           # floating orb
    mats[SLOT["blinn5SG"]] = orb_mat(s["orb"][1], "#ffffff")              # its core
    mats[SLOT["blinn3SG"]] = metal(s["cage"])                             # vine cage
    mats[SLOT["aiStandardSurface7SG"]] = metal(s["chain"])                # neck clasp
    mats[GLASS_SLOT] = glass_mat(*s["glass"])
    mn, _ = bounds([BOTTLE])
    M = Matrix.Translation(-Vector((0, 0, mn.z)))
    lq = s["liquid"]
    return [(BOTTLE, M, mats), (LIQUID, M, liquid_mat(lq[0], lq[1], lq[2], lq[3], LIQ_Z0, LIQ_Z1)),
            ("backdrop", s["inside"], None)]


# --- ribbon bow ------------------------------------------------------------------

BOW = bpy.data.objects["Bow"]
SILKS = {
    "mint": ("#1f5f63", "#3fa8a4", "#86e0d6", "#e2fff9"),        # silk_ribbon (#9fe3dc)
    "rose": ("#6b1430", "#c23a5c", "#ee6f8c", "#ffd3dc"),        # dancer_ribbon (#e86a8a)
    "gold": ("#6a4310", "#b98325", "#e6b85c", "#fff0c4"),
    "violet": ("#33175e", "#6c42b8", "#a98af0", "#efe6ff"),
}


def bow_parts(silk):
    return [(BOW, facing_pose(BOW, (0, -1, 0), toward=0.85, yaw=8), silk_mat(*SILKS[silk]))]


def gem_parts(name, pal=None, glow=0.55, toward=0.55, yaw=20.0, seed=(0.0, 0.0, 0.0)):
    ob = bpy.data.objects[name]
    pal = pal or SRC_GEM[ob.data.materials[0].name]
    return [(ob, facing_pose(ob, (0, 0, 1), toward=toward, yaw=yaw), gem_mat(pal, glow=glow, seed=seed))]


# --- capture ---------------------------------------------------------------------

def render_icon(parts, path, backdrop=None):
    for ob, M, _ in parts:
        if ob == "backdrop":
            backdrop = M
    made = [instance(ob, M, mats) for ob, M, mats in parts if ob != "backdrop"]
    pts = st.px_points(made)
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    ext = max(max(xs) - min(xs), max(ys) - min(ys))
    full = ext * SIZE / (SIZE - 2 * PAD)
    cam = st.cam
    cam.location = st.RIGHT * (cx / ir.K4) - st.UP * (cy / ir.K4) - st.FWD * 120.0
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = full / ir.K4
    cam.data.clip_start, cam.data.clip_end = 0.1, 400.0
    sc.render.resolution_percentage = 100
    sc.render.resolution_x = sc.render.resolution_y = SIZE * ir.SS
    tmp = path[:-4] + "_4x.png"
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    col = ir.load_rgba(tmp)
    # Opaque pass for the silhouette (glass counts as solid).
    for ob in made:
        for s in ob.material_slots:
            s.material = mask_mat()
    bpy.ops.render.render(write_still=True)
    sil = ir.load_rgba(tmp)
    for ob in made:
        bpy.data.objects.remove(ob)
    out = finish(col, sil, backdrop)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    ir.save_rgba(out, path)


def finish(col, sil, backdrop=None, ss=ir.SS):
    h, w = col.shape[0] // ss, col.shape[1] // ss
    ac = col[..., 3].reshape(h, ss, w, ss).mean(axis=(1, 3))
    asil = sil[..., 3].reshape(h, ss, w, ss).mean(axis=(1, 3))
    pre = (col[..., :3] * col[..., 3:4]).reshape(h, ss, w, ss, 3).mean(axis=(1, 3))
    m = asil >= 0.5
    clear = np.clip(asil - ac, 0, 1)          # glass over nothing
    if backdrop is not None:
        # Behind clear glass: the dim inside of the bottle, not the panel.
        rgb = pre + np.array(backdrop, np.float32) * (1.0 - ac)[..., None]
        alpha = 1.0 - 0.25 * clear
    else:
        rgb = pre / np.maximum(ac, 1e-4)[..., None]
        alpha = 1.0 - 0.42 * clear
    out = np.zeros((h, w, 4), np.float32)
    out[..., :3] = np.where(m[..., None], np.clip(rgb, 0, 1), 0)
    out[..., 3] = np.where(m, alpha, 0.0)
    return ir.ink_outline(out)


# --- what to render ---------------------------------------------------------------

ITEMS = {
    # existing items
    "silk_ribbon": bow_parts("mint"),
    "dancer_ribbon": bow_parts("rose"),
    "starlit_dew": bottle_parts("starlight"),
    "resonance_crystal": gem_parts("Royal", "amethyst", glow=0.85, toward=0.3),
    "resonance_charm": gem_parts("Pear (tear)", "aqua", glow=0.7, toward=0.6, yaw=-30),
    # new items (data/items.json)
    "witchlight_elixir": bottle_parts("witchlight"),
    "ember_ruby": gem_parts("Trilliant", "ruby", glow=0.6),
    "verdant_emerald": gem_parts("Emerald", "emerald", glow=0.5, toward=0.6, yaw=30),
    "sky_sapphire": gem_parts("Oval", "sapphire", glow=0.55, yaw=35),
    "sun_topaz": gem_parts("Marquise", "topaz", glow=0.6, yaw=40),
    "rose_quartz": gem_parts("Cushion", "rose", glow=0.5),
    "moonstone": gem_parts("Classic Round", "diamond", glow=0.5, toward=0.4),
}

GEM_CUTS = ["Asscher", "Classic Round", "Cross Rose", "Cushion", "Diamond", "Diamond Rose", "Emerald",
            "English Round cut", "Half Dutch rose", "Holland Rose", "Marquise", "Octagon", "Oval", "Pear (tear)",
            "Princess", "Radiant", "Royal", "Split-Brilliant", "Trilliant"]

lib_path = os.path.join(PROJECT, "data", "icon_library.json")
with open(lib_path, encoding="utf-8") as f:
    catalogue = json.load(f)
catalogue.setdefault("items", {})
catalogue.setdefault("library", {})

only = os.environ.get("GEMS_ONLY", "")
for iid, parts in ITEMS.items():
    if only and iid not in only.split(","):
        continue
    rel = f"items/{iid}.png"
    render_icon(parts, os.path.join(PROJECT, "assets", rel))
    catalogue["items"][iid] = rel
if not only:
    for cut in GEM_CUTS:
        if cut not in bpy.data.objects:
            continue
        nm = "gem_" + cut.lower().replace(" (tear)", "").replace("-", "_").replace(" ", "_")
        rel = f"icons/lib/{nm}.png"
        render_icon(gem_parts(cut), os.path.join(PROJECT, "assets", rel))
        catalogue["library"][nm] = {"path": rel, "source": cut, "kind": "gem"}
    for silk in SILKS:
        rel = f"icons/lib/ribbon_{silk}.png"
        render_icon(bow_parts(silk), os.path.join(PROJECT, "assets", rel))
        catalogue["library"]["ribbon_" + silk] = {"path": rel, "source": "Bow", "kind": "ribbon"}
    for style in BOTTLES:
        rel = f"icons/lib/bottle_{style}.png"
        render_icon(bottle_parts(style), os.path.join(PROJECT, "assets", rel))
        catalogue["library"]["bottle_" + style] = {"path": rel, "source": "Bottle", "kind": "bottle"}

catalogue["_doc"] = ("Generated by tools/blender/build_icons.py (potion / weapon / interior packs) and "
                     "tools/blender/build_gems.py (gems, magic bottle, ribbon). items: icons written to the items' "
                     "own icon paths; hud: HUD / menu icons; library: spare renders for future items.")
with open(lib_path, "w", encoding="utf-8") as f:
    json.dump(catalogue, f, indent=1)
print("gems: done", len(catalogue["items"]), "items in library")
