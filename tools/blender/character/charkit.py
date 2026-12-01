"""Character kit: builds MPFB (MakeHuman) characters in one shared, painterly
2D style and renders them for the visual novel.

Every character uses the same pieces, so the whole cast stays consistent:

* body:      MPFB base mesh + the house face stylisation (style.json
             "face_targets") + the character's own targets, Mixamo rig,
             MakeHuman eyes / lashes / brows / hair assets.
* CK_Toon:   ONE shared shader node group used by every material: light from
             the key sun (Shader to RGB) + ambient occlusion -> lit / shadow /
             deep-shadow bands with a warm terminator line and screen-space
             pencil hatching in the shadows.
* skin:      tone + blush (cheeks, nose, ears), freckles and lip colour placed
             procedurally from face landmarks, stored on the mesh as a rest
             position attribute so they stick to the skin when posed.
* eyes:      hand-drawn style iris texture painted by code in the MakeHuman
             eye UV layout (limbal ring, streaks, lid shadow, highlights).
* lines:     Grease Pencil Line Art over the character collection, width set
             in pixels per camera preset.

Import from Blender's Python with this folder on sys.path.
"""
import bpy, bmesh, os, json, math
import numpy as np
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
STYLE = json.load(open(os.path.join(HERE, "style.json"), encoding="utf-8"))
STUDIO = "CK_Studio"


def mpfb():
    from bl_ext.user_default.mpfb.services.humanservice import HumanService
    from bl_ext.user_default.mpfb.services.targetservice import TargetService
    from bl_ext.user_default.mpfb.services.locationservice import LocationService
    return HumanService, TargetService, LocationService


def srgb(h, a=1.0):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (a,)


# --- node building -----------------------------------------------------------------

class Nodes:
    """Small helper over a node tree (material or group)."""

    def __init__(self, tree):
        self.t = tree

    def n(self, kind, label=None, **props):
        node = self.t.nodes.new(kind)
        if label:
            node.name = node.label = label
        for k, v in props.items():
            setattr(node, k, v)
        return node

    def link(self, a, b):
        self.t.links.new(a, b)

    def _in(self, sock, v):
        if isinstance(v, (int, float)):
            sock.default_value = float(v)
        elif isinstance(v, tuple):
            sock.default_value = v
        else:
            self.link(v, sock)

    def math(self, op, a, b=None, c=None, clamp=False):
        m = self.n("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, v in enumerate((a, b, c)):
            if v is not None:
                self._in(m.inputs[i], v)
        return m.outputs[0]

    def vmath(self, op, a, b=None, out=0):
        m = self.n("ShaderNodeVectorMath", operation=op)
        for i, v in enumerate((a, b)):
            if v is not None:
                self._in(m.inputs[i], v)
        return m.outputs[out]

    def mixc(self, a, b, fac, blend="MIX"):
        m = self.n("ShaderNodeMix", data_type="RGBA", blend_type=blend, clamp_result=True)
        self._in(m.inputs[0], fac)
        self._in(m.inputs[6], a)
        self._in(m.inputs[7], b)
        return m.outputs[2]

    def smooth(self, x, lo, hi):
        """smoothstep(lo, hi, x) with socket or constant edges."""
        m = self.n("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP", clamp=True)
        self._in(m.inputs["Value"], x)
        self._in(m.inputs["From Min"], lo)
        self._in(m.inputs["From Max"], hi)
        return m.outputs["Result"]

    def sep(self, v):
        s = self.n("ShaderNodeSeparateXYZ")
        self._in(s.inputs[0], v)
        return s.outputs

    def value(self, label, v):
        n = self.n("ShaderNodeValue", label)
        n.outputs[0].default_value = v
        return n.outputs[0]

    def attr(self, name):
        a = self.n("ShaderNodeAttribute", attribute_name=name)
        return a


# --- the shared toon group ---------------------------------------------------------

_TOON_FRESH = False

def _socket(io, name, in_out, kind):
    for it in io.items_tree:
        if it.item_type == "SOCKET" and it.name == name and it.in_out == in_out:
            return it
    return io.new_socket(name, in_out=in_out, socket_type=kind)


def toon_group():
    """CK_Toon: (Albedo, tints, mask...) -> painterly cel shader. Shared by all materials."""
    global _TOON_FRESH
    ng = bpy.data.node_groups.get("CK_Toon")
    if ng and _TOON_FRESH:
        return ng
    # (Re)build in place once per session so every material using it follows style.json.
    if ng is None:
        ng = bpy.data.node_groups.new("CK_Toon", "ShaderNodeTree")
    ng.nodes.clear()          # sockets are kept so materials stay linked
    _TOON_FRESH = True
    T = STYLE["toon"]
    io = ng.interface
    for name, kind, dv in [("Albedo", "NodeSocketColor", (0.8, 0.8, 0.8, 1)),
                           ("Shadow Tint", "NodeSocketColor", srgb(STYLE["skin"]["shadow_tint"])),
                           ("Deep Tint", "NodeSocketColor", srgb(STYLE["skin"]["deep_tint"])),
                           ("Terminator Tint", "NodeSocketColor", srgb(STYLE["skin"]["terminator_tint"])),
                           ("Hatch Tint", "NodeSocketColor", srgb(STYLE["skin"]["hatch_tint"])),
                           ("Threshold", "NodeSocketFloat", T["threshold"]),
                           ("Softness", "NodeSocketFloat", T["softness"]),
                           ("Deep Threshold", "NodeSocketFloat", T["deep_threshold"]),
                           ("Terminator", "NodeSocketFloat", T["terminator"]),
                           ("AO Strength", "NodeSocketFloat", T["ao_strength"]),
                           ("Hatch", "NodeSocketFloat", 1.0),
                           ("Hatch Mask", "NodeSocketFloat", 0.0),
                           ("Light Offset", "NodeSocketFloat", 0.0),
                           ("Deep Mask", "NodeSocketFloat", 1.0)]:
        s = _socket(io, name, "INPUT", kind)
        s.default_value = dv
    for name, kind in (("Shader", "NodeSocketShader"), ("Color", "NodeSocketColor"),
                       ("Light", "NodeSocketFloat"), ("Lit", "NodeSocketFloat")):
        _socket(io, name, "OUTPUT", kind)
    N = Nodes(ng)
    gi = N.n("NodeGroupInput")
    go = N.n("NodeGroupOutput")
    I = gi.outputs
    # Light from the key sun (strength pi -> facing = 1.0), with cast shadows.
    diff = N.n("ShaderNodeBsdfDiffuse")
    diff.inputs["Color"].default_value = (1, 1, 1, 1)
    s2r = N.n("ShaderNodeShaderToRGB")
    N.link(diff.outputs[0], s2r.inputs[0])
    bw = N.n("ShaderNodeRGBToBW")
    N.link(s2r.outputs["Color"], bw.inputs[0])
    L = bw.outputs[0]
    ao = N.n("ShaderNodeAmbientOcclusion", samples=8)
    ao.inputs["Distance"].default_value = 0.025
    aof = N.math("ADD", N.math("MULTIPLY", N.math("SUBTRACT", ao.outputs["AO"], 1.0), I["AO Strength"]), 1.0)
    L = N.math("MULTIPLY", L, aof)
    L = N.math("ADD", L, I["Light Offset"])
    th, sf = I["Threshold"], I["Softness"]
    lit = N.smooth(L, N.math("SUBTRACT", th, sf), N.math("ADD", th, sf))
    dth = I["Deep Threshold"]
    deep = N.math("SUBTRACT", 1.0, N.smooth(L, N.math("SUBTRACT", dth, sf), N.math("ADD", dth, sf)))
    deep = N.math("MULTIPLY", deep, I["Deep Mask"])
    term = N.math("SUBTRACT", 1.0, N.smooth(N.math("ABSOLUTE", N.math("SUBTRACT", L, th)), 0.0, N.math("MULTIPLY", sf, 2.2)))
    alb = I["Albedo"]
    shadowc = N.mixc(alb, I["Shadow Tint"], 1.0, "MULTIPLY")
    deepc = N.mixc(alb, I["Deep Tint"], 1.0, "MULTIPLY")
    col = N.mixc(shadowc, alb, lit)
    termc = N.mixc(col, I["Terminator Tint"], 1.0, "MULTIPLY")
    col = N.mixc(col, termc, N.math("MULTIPLY", term, I["Terminator"]))
    col = N.mixc(col, deepc, deep)
    # Pencil hatching in screen space (spacing in pixels, set per render by
    # set_render_pixels()): diagonal strokes broken into dashes.
    tc = N.n("ShaderNodeTexCoord")
    win = N.sep(tc.outputs["Window"])
    px = N.math("MULTIPLY", win[0], N.value("res_x", 1024.0))
    py = N.math("MULTIPLY", win[1], N.value("res_y", 1280.0))
    a = math.radians(T["hatch_angle_deg"])
    u = N.math("ADD", N.math("MULTIPLY", px, math.cos(a)), N.math("MULTIPLY", py, math.sin(a)))
    v = N.math("SUBTRACT", N.math("MULTIPLY", py, math.cos(a)), N.math("MULTIPLY", px, math.sin(a)))
    sp = T["hatch_spacing_px"]
    fu = N.math("MULTIPLY", N.math("ABSOLUTE", N.math("SUBTRACT", N.math("FRACT", N.math("DIVIDE", u, sp)), 0.5)), sp)
    stripe = N.math("SUBTRACT", 1.0, N.smooth(fu, T["hatch_width_px"] * 0.5 - 0.5, T["hatch_width_px"] * 0.5 + 0.5))
    comb = N.n("ShaderNodeCombineXYZ")
    N.link(N.math("FLOOR", N.math("DIVIDE", u, sp)), comb.inputs[0])
    N.link(N.math("DIVIDE", v, T["hatch_dash_px"]), comb.inputs[1])
    nz = N.n("ShaderNodeTexNoise", noise_dimensions="2D")
    nz.inputs["Scale"].default_value = 1.0
    nz.inputs["Detail"].default_value = 0.0
    N.link(comb.outputs[0], nz.inputs["Vector"])
    dash = N.smooth(nz.outputs["Fac"], 0.53, 0.58)
    band = N.math("MULTIPLY", N.math("SUBTRACT", 1.0, lit), N.smooth(L, N.math("SUBTRACT", th, 0.22), th))
    hon = N.math("MULTIPLY", N.math("ADD", I["Hatch Mask"], band, clamp=True), I["Hatch"])
    hatch = N.math("MULTIPLY", N.math("MULTIPLY", stripe, dash), hon)
    hc = N.mixc(col, I["Hatch Tint"], 1.0, "MULTIPLY")
    col = N.mixc(col, hc, hatch)
    em = N.n("ShaderNodeEmission")
    N.link(col, em.inputs["Color"])
    N.link(em.outputs[0], go.inputs["Shader"])
    N.link(col, go.inputs["Color"])
    N.link(L, go.inputs["Light"])
    N.link(lit, go.inputs["Lit"])
    return ng


def set_render_pixels(w, h):
    ng = toon_group()
    ng.nodes["res_x"].outputs[0].default_value = float(w)
    ng.nodes["res_y"].outputs[0].default_value = float(h)


def new_material(name):
    m = bpy.data.materials.get(name)
    if m:
        bpy.data.materials.remove(m)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.node_tree.nodes.clear()
    return m, Nodes(m.node_tree)


def toon_node(N, **inputs):
    g = N.n("ShaderNodeGroup")
    g.node_tree = toon_group()
    for k, v in inputs.items():
        N._in(g.inputs[k], v)
    return g


# --- body ------------------------------------------------------------------------

def _rest_positions(body):
    """Vertex positions with all shape keys applied but no armature / mask."""
    states = [(m, m.show_viewport) for m in body.modifiers]
    for m, _ in states:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    me = ev.to_mesh()
    co = np.array([tuple(v.co) for v in me.vertices], np.float32)
    ev.to_mesh_clear()
    for m, s in states:
        m.show_viewport = s
    return co


def _group_weights(body, name, n):
    g = body.vertex_groups.get(name)
    w = np.zeros(n, np.float32)
    if g is None:
        return w
    gi = g.index
    for v in body.data.vertices:
        for e in v.groups:
            if e.group == gi:
                w[v.index] = e.weight
    return w


def landmarks(body, co):
    n = len(co)
    lm = {}
    for key, grp in [("eye_l", "joint-l-eye"), ("eye_r", "joint-r-eye"), ("mouth", "joint-mouth"),
                     ("jaw", "joint-jaw"), ("head", "joint-head"), ("neck", "joint-neck"),
                     ("clav_l", "joint-l-clavicle"), ("clav_r", "joint-r-clavicle")]:
        w = _group_weights(body, grp, n)
        lm[key] = Vector(tuple(co[w > 0.5].mean(axis=0))) if (w > 0.5).any() else Vector()
    skin = _group_weights(body, "body", n) > 0.5

    def surface(x, z, tol=0.007):
        m = skin & (np.abs(co[:, 0] - x) < tol) & (np.abs(co[:, 2] - z) < tol)
        idx = np.where(m)[0]
        return Vector(tuple(co[idx[np.argmin(co[idx, 1])]])) if len(idx) else Vector((x, 0, z))

    e = lm["eye_l"]
    mz = lm["mouth"].z
    lm["cheek_l"] = surface(lm["eye_l"].x * 1.12, e.z - (e.z - mz) * 0.55)
    lm["cheek_r"] = surface(lm["eye_r"].x * 1.12, e.z - (e.z - mz) * 0.55)
    lm["nose"] = surface(0.0, e.z - (e.z - mz) * 0.62, tol=0.004)
    lm["bridge"] = surface(0.0, e.z - (e.z - mz) * 0.25, tol=0.004)
    lm["top"] = Vector((0, 0, float(co[skin, 2].max())))
    lw = _group_weights(body, "lips", n)
    lm["lips"] = Vector(tuple((co * lw[:, None]).sum(axis=0) / max(lw.sum(), 1e-6)))
    lp = co[lw > 0.9]
    lm["lips_size"] = Vector((float(np.ptp(lp[:, 0])) / 2, 0.0, float(np.ptp(lp[:, 2])) / 2))
    face = skin & (np.abs(co[:, 0]) < 0.004) & (co[:, 1] < lm["eye_l"].y + 0.01) & (co[:, 2] < mz) & (co[:, 2] > lm["neck"].z)
    i = np.where(face)[0]
    lm["chin"] = Vector(tuple(co[i[np.argmin(co[i, 2])]])) if len(i) else lm["jaw"]
    return lm


def build_body(spec, coll):
    HS, TS, LS = mpfb()
    macro = TS.get_default_macro_info_dict()
    b = spec.get("body", {})
    for k in ("gender", "age", "muscle", "weight", "proportions", "height", "cupsize", "firmness"):
        if k in b:
            macro[k] = b[k]
    if "race" in b:
        macro["race"] = b["race"]
    body = HS.create_human(macro_detail_dict=macro)
    targets = {k: v for k, v in STYLE["face_targets"].items() if not k.startswith("_")}
    targets.update(spec.get("targets", {}))
    if targets:
        TS.bulk_load_targets(body, [{"target": k, "value": v} for k, v in targets.items()])
    if spec.get("face_fit") or STYLE.get("face_fit"):
        import facefit
        F = dict(STYLE.get("face_fit", {}))
        F.update(spec.get("face_fit", {}))
        facefit.fit(body, F)
    else:
        import facewarp
        W = dict(STYLE["face_warp"])
        W.update(spec.get("face_warp", {}))
        facewarp.warp(body, W)
    rig = HS.add_builtin_rig(body, "mixamo")
    U = LS.get_user_data()
    assets = {}
    for kind, folder, key in [("Eyes", "eyes", None), ("Eyelashes", "eyelashes", "lashes"),
                              ("Eyebrows", "eyebrows", "brows"), ("Hair", "hair", "hair")]:
        if key is None:
            path = os.path.join(U, "eyes", "high-poly", "high-poly.mhclo")
        else:
            a = spec.get(key, {}).get("asset")
            if not a:
                continue
            path = os.path.join(U, folder, a, a + ".mhclo")
        assets[kind] = HS.add_mhclo_asset(path, body, asset_type=kind, subdiv_levels=0)
    # Everything into the character's collection.
    objs = [body, rig] + list(assets.values())
    for o in objs:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        coll.objects.link(o)
    sid = spec["id"]
    body.name, rig.name = "CHR_%s_body" % sid, "CHR_%s_rig" % sid
    for k, o in assets.items():
        o.name = "CHR_%s_%s" % (sid, k.lower())
    sub = body.modifiers.new("Smooth", "SUBSURF")
    sub.levels, sub.render_levels = 1, 1
    return body, rig, assets


def store_skin_attributes(body):
    co = _rest_positions(body)
    me = body.data
    for nm in ("ck_rest", "ck_masks"):
        if nm in me.attributes:
            me.attributes.remove(me.attributes[nm])
    a = me.attributes.new("ck_rest", "FLOAT_VECTOR", "POINT")
    a.data.foreach_set("vector", co.ravel())
    n = len(co)
    m = np.zeros((n, 4), np.float32)
    m[:, 0] = _group_weights(body, "lips", n)
    m[:, 1] = _group_weights(body, "ears", n)
    m[:, 2] = _group_weights(body, "nipple", n)
    m[:, 3] = 1.0
    c = me.color_attributes.new("ck_masks", "FLOAT_COLOR", "POINT")
    c.data.foreach_set("color", m.ravel())
    return landmarks(body, co)


# --- materials -----------------------------------------------------------------------

def _blob(N, rest, centre, radius):
    d = N.vmath("DISTANCE", rest, tuple(centre), out=1)
    return N.math("EXPONENT", N.math("MULTIPLY", N.math("MULTIPLY", d, d), -1.0 / (radius * radius)))


def skin_material(spec, lm):
    S, sk = STYLE["skin"], spec.get("skin", {})
    m, N = new_material("CK_skin_%s" % spec["id"])
    out = N.n("ShaderNodeOutputMaterial")
    rest = N.attr("ck_rest").outputs["Vector"]
    masks = N.sep(N.attr("ck_masks").outputs["Color"])
    tone = srgb(sk.get("tone", "#f4dcd2"))
    # Blush: cheeks, nose tip, ears.
    bl = N.math("MAXIMUM", _blob(N, rest, lm["cheek_l"], 0.017), _blob(N, rest, lm["cheek_r"], 0.017))
    nose_b = N.math("MAXIMUM", _blob(N, rest, lm["nose"], 0.008), N.math("MULTIPLY", _blob(N, rest, lm["bridge"], 0.006), 0.6))
    bl = N.math("MAXIMUM", bl, N.math("MULTIPLY", nose_b, 0.45))
    bl = N.math("MAXIMUM", bl, N.math("MULTIPLY", masks[1], 0.6))
    bl = N.math("MULTIPLY", bl, float(sk.get("blush", 0.5)))
    col = N.mixc(tone, srgb(S["blush"]), bl)
    # Pink eyelids and under-eye (the tired, soft look of the reference).
    E = STYLE["eyes"]
    lid = under = None
    for side in ("eye_l", "eye_r"):
        c = lm[side]
        l1 = _blob(N, rest, (c.x, c.y - 0.012, c.z + 0.007), 0.008)
        u1 = _blob(N, rest, (c.x * 1.03, c.y - 0.012, c.z - 0.0095), 0.0085)
        lid = l1 if lid is None else N.math("MAXIMUM", lid, l1)
        under = u1 if under is None else N.math("MAXIMUM", under, u1)
    col = N.mixc(col, srgb(E["lid"]), N.math("MULTIPLY", lid, 0.5))
    col = N.mixc(col, srgb(E["under_eye"]), N.math("MULTIPLY", under, 0.55))
    # Nose tip highlight (painted shine).
    tip = Vector((lm["nose"].x, lm["nose"].y - 0.002, lm["nose"].z + 0.003))
    col = N.mixc(col, srgb("#fff1ec"), N.math("MULTIPLY", _blob(N, rest, tip, 0.0028), 0.75))
    bl = N.math("MAXIMUM", bl, N.math("MULTIPLY", under, 0.7))
    # Lips.
    # Lips: soft edged, upper lip darker, lower lip lighter (as painted).
    # The lips vertex group is coarse: keep an ellipse inside it.
    ls = lm["lips_size"]
    d = N.vmath("SUBTRACT", rest, tuple(lm["lips"]))
    dc = N.sep(d)
    e = N.math("ADD", N.math("POWER", N.math("DIVIDE", dc[0], ls.x * 0.82), 2.0),
               N.math("POWER", N.math("DIVIDE", dc[2], ls.z * 0.62), 2.0))
    lipm = N.math("MULTIPLY", N.smooth(masks[0], 0.5, 0.9), N.math("SUBTRACT", 1.0, N.smooth(e, 0.6, 1.0)))
    lipc = srgb(sk.get("lips", "#d88a86"))
    upper = N.smooth(N.sep(rest)[2], lm["lips"].z - 0.0015, lm["lips"].z + 0.0015)
    darker = tuple(c * 0.62 for c in lipc[:3]) + (1.0,)
    lip = N.mixc(lipc, darker, upper)
    col = N.mixc(col, lip, N.math("MULTIPLY", lipm, 0.9))
    # Freckles over the nose bridge and cheeks.
    fr = float(sk.get("freckles", 0.0))
    if fr > 0:
        area = N.math("MAXIMUM", _blob(N, rest, lm["cheek_l"], 0.022), _blob(N, rest, lm["cheek_r"], 0.022))
        area = N.math("MAXIMUM", area, _blob(N, rest, lm["bridge"], 0.014))
        vo = N.n("ShaderNodeTexVoronoi")
        vo.inputs["Scale"].default_value = 520.0
        N.link(rest, vo.inputs["Vector"])
        dot = N.math("LESS_THAN", vo.outputs["Distance"], 0.27)
        keep = N.math("LESS_THAN", N.sep(vo.outputs["Color"])[0], N.math("MULTIPLY", area, fr))
        f = N.math("MULTIPLY", dot, keep)
        col = N.mixc(col, srgb(S["freckle"]), N.math("MULTIPLY", f, 0.75))
    # Hatching where the blush is.
    # The graphic near-black shadow only in the band just under the jaw.
    rz = N.sep(rest)[2]
    cz = lm["chin"].z
    # ... following the jaw line: jaw height ~ chin + a * x^2
    rx = N.sep(rest)[0]
    jawz = N.math("ADD", cz, N.math("MULTIPLY", N.math("MULTIPLY", rx, rx), 9.0))
    dz = N.math("SUBTRACT", rz, jawz)
    under = N.math("MULTIPLY", N.smooth(dz, -0.03, -0.02), N.math("SUBTRACT", 1.0, N.smooth(dz, 0.004, 0.012)))
    # Cooler, mauve shadows on the neck below the jaw.
    shadow_t = N.mixc(srgb(S["shadow_tint"]), srgb(S["neck_shadow_tint"]), N.smooth(rz, cz, cz - 0.03))
    g = toon_node(N, **{"Albedo": col, "Hatch Mask": N.math("MULTIPLY", N.smooth(bl, 0.3, 0.55), 0.9),
                        "Deep Mask": under, "Shadow Tint": shadow_t, "Terminator": 0.12})
    N.link(g.outputs["Shader"], out.inputs["Surface"])
    return m


def _alpha_card(name, tex_image, color, toon=None, threshold=0.35):
    """Card assets (lashes, brows, hair): texture alpha cut-out, flat or toon colour."""
    m, N = new_material(name)
    out = N.n("ShaderNodeOutputMaterial")
    tx = N.n("ShaderNodeTexImage", image=tex_image)
    a = N.math("GREATER_THAN", tx.outputs["Alpha"], threshold)
    if toon is None:
        em = N.n("ShaderNodeEmission")
        em.inputs["Color"].default_value = color
        sh = em.outputs[0]
    else:
        g = toon_node(N, **toon)
        sh = g.outputs["Shader"]
    tr = N.n("ShaderNodeBsdfTransparent")
    mx = N.n("ShaderNodeMixShader")
    N.link(a, mx.inputs[0])
    N.link(tr.outputs[0], mx.inputs[1])
    N.link(sh, mx.inputs[2])
    N.link(mx.outputs[0], out.inputs["Surface"])
    m.surface_render_method = "DITHERED"
    return m


def _asset_image(obj):
    for mat in obj.data.materials:
        if mat and mat.use_nodes:
            for n in mat.node_tree.nodes:
                if n.type == "TEX_IMAGE" and n.image and ("diffuse" in n.name.lower() or "diffuse" in n.label.lower() or n.image.name.lower().endswith(".png")):
                    return n.image
    return None


def iris_image(spec, size=1024):
    """Painted iris + sclera in the MakeHuman eye UV layout: pale iris, dark
    rim, strong shadow band under the lid, soft highlight, greyed sclera edge."""
    E, ey = STYLE["eyes"], spec.get("eyes", {})
    lin = lambda h: np.array(srgb(h)[:3], np.float32)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    img = np.ones((size, size, 3), np.float32) * lin(E["sclera"])
    R = 115.0 / 1024 * size * E["iris_scale"]
    c_iris, c_dark = lin(ey.get("iris", "#a9bcd3")), lin(ey.get("iris_dark", "#56698a"))
    rng = np.random.default_rng(7)
    centres = [(cx / 1024 * size, cy / 1024 * size) for cx, cy in ((720.0, 302.0), (298.0, 718.0))]
    # Sclera first, for both eyes at once (distance to the NEAREST iris), so one
    # eye's sclera shading can never paint over the other eye's iris.
    rn = np.minimum(*[np.hypot(xx - cx, yy - cy) for cx, cy in centres]) / R
    edge = np.clip((rn - 1.3) / 1.4, 0, 1)[..., None]
    img = img * (1 - edge) + lin(E["sclera_edge"]) * edge
    for cx, cy in centres:
        dx, dy = xx - cx, yy - cy
        r = np.hypot(dx, dy) / R
        ang = np.arctan2(dy, dx)
        inside = r < 1.0
        # iris: soft gradient (darker rim, lighter towards the pupil) + faint fibres
        fib = np.zeros_like(r)
        for k in range(6):
            f, ph = rng.uniform(9, 31), rng.uniform(0, 6.3)
            fib += np.sin(ang * f + ph)
        fib = fib / 6.0 * 0.5 + 0.5
        t = np.clip(1.15 - r * 0.95, 0, 1) * 0.85 + fib * 0.15
        col = c_dark * (1 - t[..., None]) + c_iris * t[..., None]
        # the upper lid's shadow: a dark band over the top of the iris
        lid = np.clip((-(dy / R) - 0.05) / 0.35, 0, 1)[..., None]
        col = col * (1 - 0.62 * lid) + c_dark * 0.25 * lid
        ring = np.clip((r - 0.8) / 0.14, 0, 1)[..., None]
        col = col * (1 - ring) + lin(E["limbal"]) * ring
        pr = np.clip((0.34 - r) / 0.03, 0, 1)[..., None]
        col = col * (1 - pr) + lin(E["pupil"]) * pr
        img[inside] = col[inside]
        # highlights (fixed: the eyes look at the camera)
        for hx, hy, hr, a in ((-0.32, -0.36, 0.2, 1.0), (0.38, 0.4, 0.07, 0.75)):
            hd = np.hypot(dx / R - hx, dy / R - hy) / hr
            ha = (np.clip((1.0 - hd) / 0.15, 0, 1) * a)[..., None]
            img = img * (1 - ha) + ha
    im = bpy.data.images.new("CK_iris_%s" % spec["id"], size, size, alpha=False)
    rgba = np.concatenate([img, np.ones((size, size, 1), np.float32)], axis=2)[::-1]
    im.pixels[:] = rgba.ravel()
    im.pack()
    return im


def eye_material(spec):
    E = STYLE["eyes"]
    m, N = new_material("CK_eyes_%s" % spec["id"])
    out = N.n("ShaderNodeOutputMaterial")
    tx = N.n("ShaderNodeTexImage", image=iris_image(spec))
    g = toon_node(N, **{"Albedo": tx.outputs["Color"], "Shadow Tint": srgb(E["shadow_tint"]),
                        "Terminator": 0.0, "Hatch": 0.0, "AO Strength": 0.0, "Light Offset": 0.12,
                        # The painted iris carries its own lid shadow: no hard 3D cast shadows on the eye.
                        "Threshold": -1.0, "Deep Mask": 0.0})
    N.link(g.outputs["Shader"], out.inputs["Surface"])
    return m


def hair_material(spec, img):
    h = spec.get("hair", {})
    base = srgb(h.get("color", "#93452f"))
    sh = srgb(h.get("shadow", "#5e2a22"))
    tint = tuple(min(1.0, s / max(b, 1e-3)) for s, b in zip(sh[:3], base[:3])) + (1.0,)
    return _alpha_card("CK_hair_%s" % spec["id"], img, None, toon={
        "Albedo": base, "Shadow Tint": tint, "Terminator": 0.25, "Terminator Tint": srgb("#ffb08f"),
        "Hatch Tint": srgb("#9a6a5e"), "Deep Tint": srgb("#3a2422")}, threshold=0.4)


def apply_materials(spec, body, assets, lm):
    mat = skin_material(spec, lm)
    body.data.materials.clear()
    body.data.materials.append(mat)
    if "Eyes" in assets:
        o = assets["Eyes"]
        o.data.materials.clear()
        o.data.materials.append(eye_material(spec))
        clear, N = new_material("CK_cornea")
        out = N.n("ShaderNodeOutputMaterial")
        N.link(N.n("ShaderNodeBsdfTransparent").outputs[0], out.inputs["Surface"])
        o.data.materials.append(clear)
        # The cornea shell is UV-mapped to the corner disc of the eye texture.
        uv = o.data.uv_layers.active.data
        for p in o.data.polygons:
            us = [uv[li].uv for li in p.loop_indices]
            cu = sum(u.x for u in us) / len(us)
            cv = sum(u.y for u in us) / len(us)
            p.material_index = 1 if (cu > 0.85 and cv < 0.15) else 0
    for kind, key, dflt in (("Eyelashes", "lashes", "#1f1416"), ("Eyebrows", "brows", "#4a2a20")):
        if kind in assets:
            o = assets[kind]
            img = _asset_image(o)
            o.data.materials.clear()
            o.data.materials.append(_alpha_card("CK_%s_%s" % (key, spec["id"]), img,
                                                srgb(spec.get(key, {}).get("color", dflt)),
                                                threshold=0.12 if key == "lashes" else 0.3))
    if "Hair" in assets:
        o = assets["Hair"]
        img = _asset_image(o)
        o.data.materials.clear()
        o.data.materials.append(hair_material(spec, img))


# --- studio: light, world, line art, camera ----------------------------------------------

def studio():
    sc = bpy.context.scene
    coll = bpy.data.collections.get(STUDIO)
    if coll is None:
        coll = bpy.data.collections.new(STUDIO)
        sc.collection.children.link(coll)
    Lt = STYLE["light"]
    key = bpy.data.objects.get("CK_Key")
    if key is None:
        key = bpy.data.objects.new("CK_Key", bpy.data.lights.new("CK_Key", "SUN"))
        coll.objects.link(key)
    key.data.energy = math.pi * Lt["key_strength"]
    key.data.angle = math.radians(Lt["key_angle_deg"])
    try:
        key.data.shadow_maximum_resolution = 0.0005
    except Exception:
        pass
    key.data.use_shadow = True
    key.rotation_euler = Vector(Lt["key_dir"]).normalized().to_track_quat("-Z", "Y").to_euler()
    cam = bpy.data.objects.get("CK_Camera")
    if cam is None:
        cam = bpy.data.objects.new("CK_Camera", bpy.data.cameras.new("CK_Camera"))
        coll.objects.link(cam)
    sc.camera = cam
    w = sc.world or bpy.data.worlds.new("World")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0, 0, 0, 1)
    bg.inputs[1].default_value = 0.0
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    try:
        sc.eevee.taa_render_samples = 32
        sc.eevee.shadow_resolution_scale = 1.0
        sc.eevee.shadow_ray_count = 3
        sc.eevee.shadow_step_count = 12
    except Exception:
        pass
    # Leftovers of the default startup scene.
    for o in list(bpy.data.objects):
        if o.name in ("Cube", "Light", "Camera"):
            bpy.data.objects.remove(o)
    return coll


def lineart(char_coll):
    """Grease Pencil Line Art over a character collection."""
    name = "CK_Lines_" + char_coll.name
    gpo = bpy.data.objects.get(name)
    if gpo is None:
        bpy.ops.object.grease_pencil_add(type="LINEART_SCENE")
        gpo = bpy.context.object
        gpo.name = name
        for c in list(gpo.users_collection):
            c.objects.unlink(gpo)
        char_coll.objects.link(gpo)
    L = STYLE["line"]
    mod = next(m for m in gpo.modifiers if m.type == "LINEART")
    mod.source_type = "COLLECTION"
    mod.source_collection = char_coll
    mod.use_contour = True
    mod.use_crease = True
    mod.crease_threshold = math.radians(L["crease_deg"])
    mod.use_intersection = True
    mod.use_loose = False
    mod.use_material = False
    mod.use_edge_mark = False
    mod.use_back_face_culling = False
    mat = gpo.data.materials[0]
    mat.grease_pencil.color = srgb(L["color"])
    # Heavier outer silhouette: a second Line Art pass, silhouette of the group only.
    sil = next((m for m in gpo.modifiers if m.name == "Silhouette"), None)
    if sil is None:
        sil = gpo.modifiers.new("Silhouette", "LINEART")
        sil.source_type = "COLLECTION"
        sil.target_layer = mod.target_layer
        sil.target_material = mod.target_material
    sil.source_collection = char_coll
    for k in ("use_crease", "use_intersection", "use_loose", "use_material", "use_edge_mark"):
        setattr(sil, k, False)
    sil.use_contour = True
    sil.silhouette_filtering = "GROUP"
    # Line weight like ink (all strokes): tapered ends + slow pressure changes;
    # the silhouette pass above is drawn heavier than the inner lines.
    for m in [m for m in gpo.modifiers if m.type != "LINEART"]:
        gpo.modifiers.remove(m)
    taper = gpo.modifiers.new("Taper", "GREASE_PENCIL_THICKNESS")
    taper.use_custom_curve = True
    taper.thickness_factor = 1.0
    try:
        cm = taper.custom_curve
        pts = cm.curves[0].points
        while len(pts) > 2:
            pts.remove(pts[1])
        pts[0].location = (0.0, L["taper_end"])
        pts[1].location = (1.0, L["taper_end"])
        pts.new(0.18, 1.0)
        pts.new(0.82, 1.0)
        cm.update()
    except Exception as e:
        print("taper curve:", e)
    nm = gpo.modifiers.new("Pressure", "GREASE_PENCIL_NOISE")
    nm.factor = 0.0
    nm.factor_strength = 0.0
    nm.factor_thickness = L["noise"]
    nm.noise_scale = L["noise_scale"]
    return gpo


def set_usage(objs, usage):
    for o in objs:
        o.lineart.usage = usage


def frame_camera(lm, top, bottom, res, focal=85.0, aim_z=None):
    """Front camera (character faces -Y) framing [bottom, top] vertically."""
    sc = bpy.context.scene
    cam = sc.camera
    H = top - bottom
    cam.data.type = "PERSP"
    cam.data.lens = focal
    cam.data.sensor_fit = "VERTICAL"
    cam.data.sensor_height = 24.0
    d = H * focal / 24.0
    cz = (top + bottom) / 2
    cam.location = Vector((0.0, lm["eye_l"].y - d, cz))      # d from the face plane
    cam.rotation_euler = (math.radians(90), 0, 0)
    cam.data.clip_start, cam.data.clip_end = 0.05, 50.0
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    set_render_pixels(*res)
    return H / res[1]          # metres per pixel at the subject


def set_line_width(gpo, m_per_px):
    L = STYLE["line"]
    for mod in gpo.modifiers:
        if mod.type == "LINEART":
            w = L["silhouette_px"] if mod.name == "Silhouette" else L["width_px"]
            mod.radius = w * 0.5 * m_per_px


def character_collection(cid, fresh=True):
    name = "CHR_" + cid
    coll = bpy.data.collections.get(name)
    if coll and fresh:
        for o in list(coll.all_objects):
            bpy.data.objects.remove(o)
        bpy.data.collections.remove(coll)
        coll = None
    if coll is None:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    return coll


# --- posing ------------------------------------------------------------------------------

# Poses as bone directions in armature space (character faces -Y, its left
# is +X), applied parent to child. Works on every body shape.
POSES = {
    "relaxed": [
        ("mixamorig:LeftArm", (0.2, 0.03, -1.0)), ("mixamorig:RightArm", (-0.2, 0.03, -1.0)),
        ("mixamorig:LeftForeArm", (0.1, -0.12, -1.0)), ("mixamorig:RightForeArm", (-0.1, -0.12, -1.0)),
        ("mixamorig:LeftHand", (0.06, -0.1, -1.0)), ("mixamorig:RightHand", (-0.06, -0.1, -1.0)),
    ],
}


def pose(rig, name):
    """Applies a named pose from POSES (all other bones back to rest)."""
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    bpy.context.view_layer.update()
    for bone, direction in POSES.get(name, []):
        pb = rig.pose.bones.get(bone)
        if pb is None:
            continue
        M = pb.matrix.copy()
        head = M.translation.copy()
        d = (pb.tail - pb.head).normalized()
        R = d.rotation_difference(Vector(direction).normalized()).to_matrix().to_4x4()
        pb.matrix = Matrix.Translation(head) @ R @ Matrix.Translation(-head) @ M
        bpy.context.view_layer.update()
