"""Drawn eye details for the character kit.

The lid outline is found by ray casting from the front: where the eyeball is
visible through the skin is the eye opening, its top edge is the upper lid
margin, its bottom edge the lower one. On that outline we build flat "ink"
geometry that sits just in front of the skin (conformed by ray casts):

* upper liner:  thin at the inner corner, thick towards the outer corner,
                ending in a small upturned wing;
* lashes:       a few clumped, tapered strokes along the outer upper lid;
* lower liner:  a thin partial line on the outer lower lid + short lashes;
* lid crease:   a fine line above the upper lid.

Everything is one object weighted to the head bone, so it follows the head.
Sizes are in style.json "eye_ink" as fractions of the eye opening width, so
they scale with every face.
"""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def _bvh(obj, skip_material=None, mods_off=("ARMATURE",)):
    states = [(m, m.show_viewport) for m in obj.modifiers]
    for m, _ in states:
        if m.type in mods_off:
            m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    mw = obj.matrix_world
    verts = [mw @ v.co for v in me.vertices]
    polys = [tuple(p.vertices) for p in me.polygons if skip_material is None or p.material_index != skip_material]
    tree = BVHTree.FromPolygons(verts, polys)
    ev.to_mesh_clear()
    for m, s in states:
        m.show_viewport = s
    return tree


class Surfaces:
    """Front ray casts against the skin and the eyeballs (rest pose)."""

    def __init__(self, body, eyes):
        self.skin = _bvh(body)
        self.eye = _bvh(eyes, skip_material=1)      # without the cornea shell

    def hit(self, x, z, which="front"):
        o, d = Vector((x, -1.0, z)), Vector((0, 1, 0))
        hs = self.skin.ray_cast(o, d)
        he = self.eye.ray_cast(o, d)
        if which == "skin":
            return hs[0]
        if which == "eye":
            return he[0]
        cand = [h for h in (hs, he) if h[0] is not None]
        return min(cand, key=lambda h: h[3])[0] if cand else None

    def eye_visible(self, x, z):
        hs = self.skin.ray_cast(Vector((x, -1.0, z)), Vector((0, 1, 0)))
        he = self.eye.ray_cast(Vector((x, -1.0, z)), Vector((0, 1, 0)))
        return he[0] is not None and (hs[0] is None or he[3] < hs[3] - 1e-5)


def lid_outline(S, centre, step=0.0003):
    """Upper and lower lid margins as arrays of (x, z), inner -> outer corner."""
    cx, cz = centre.x, centre.z
    cols = []
    x = cx - 0.025
    while x < cx + 0.025:
        zs = [z for z in np.arange(cz - 0.012, cz + 0.012, step * 0.6) if S.eye_visible(x, z)]
        if zs:
            cols.append((x, max(zs), min(zs)))
        x += step
    if not cols:
        raise RuntimeError("no eye opening found")
    cols = np.array(cols)
    # Keep the main opening (longest run of adjacent columns).
    gaps = np.where(np.diff(cols[:, 0]) > step * 1.5)[0]
    runs = np.split(cols, gaps + 1)
    cols = max(runs, key=len)
    if centre.x < 0:
        cols = cols[::-1]                 # inner corner first (inner = towards x = 0)
    up = np.stack([cols[:, 0], cols[:, 1]], 1)
    lo = np.stack([cols[:, 0], cols[:, 2]], 1)
    k = np.ones(5) / 5.0                  # smooth the stair-stepping
    for a in (up, lo):
        a[2:-2, 1] = np.convolve(a[:, 1], k, mode="valid")
    return up, lo


class Ink:
    """Accumulates flat strokes (triangle strips) conformed to the face."""

    def __init__(self, S, lift=0.0003):
        self.S, self.lift = S, lift
        self.verts, self.faces, self.cols = [], [], []

    def place(self, x, z, extra=0.0):
        h = self.S.hit(x, z)
        if h is None:
            h = self.S.hit(x, z, "skin") or Vector((x, -0.12, z))
        return Vector((h.x, h.y - self.lift - extra, h.z))

    def strip(self, left, right, colour, extra=0.0, rows=4):
        """left / right: lists of (x, z) along the stroke (same length). Every
        cross-section sits at the front-most surface depth found across (and
        just around) it, so the lid rim can never poke through the ink."""
        base = len(self.verts)
        n = len(left)
        for (lx, lz), (rx, rz) in zip(left, right):
            ys = []
            for f in np.linspace(-0.25, 1.25, 9):
                h = self.S.hit(lx + (rx - lx) * f, lz + (rz - lz) * f)
                if h is not None:
                    ys.append(h.y)
            y = (min(ys) if ys else -0.12) - self.lift - extra
            for r in range(rows + 1):
                f = r / rows
                self.verts.append(Vector((lx + (rx - lx) * f, y, lz + (rz - lz) * f)))
        k = rows + 1
        for i in range(n - 1):
            for r in range(rows):
                a = base + i * k + r
                self.faces.append((a, a + 1, a + 1 + k, a + k))
                self.cols.append(colour)

    def stroke(self, pts, widths, colour, normal_sign=1.0, extra=0.0):
        """Centre line pts (x, z) with per-point half widths."""
        pts = np.asarray(pts, float)
        t = np.gradient(pts, axis=0)
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        nrm = np.stack([-t[:, 1], t[:, 0]], 1) * normal_sign
        w = np.asarray(widths, float)[:, None]
        self.strip(list(pts - nrm * w), list(pts + nrm * w), colour, extra)

    def build(self, name, coll, rig, mats):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        for mi, p in enumerate(me.polygons):
            p.material_index = self.cols[mi]
        for m in mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(name, me)
        coll.objects.link(ob)
        vg = ob.vertex_groups.new(name="mixamorig:Head")
        vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
        mod = ob.modifiers.new("Armature", "ARMATURE")
        mod.object = rig
        ob.lineart.usage = "EXCLUDE"
        return ob


def _resample(pts, n):
    pts = np.asarray(pts, float)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
    s = np.linspace(0, d[-1], n)
    return np.stack([np.interp(s, d, pts[:, 0]), np.interp(s, d, pts[:, 1])], 1)


def build_eye_ink(body, eyes, rig, coll, lm, style, spec_id):
    """Returns the ink object (materials: 0 = liner, 1 = crease)."""
    E = style["eye_ink"]
    S = Surfaces(body, eyes)
    ink = Ink(S)
    INK, CREASE = 0, 1
    for side in ("eye_l", "eye_r"):
        c = lm[side]
        up, lo = lid_outline(S, c)
        W = abs(up[-1, 0] - up[0, 0])                     # opening width
        out = 1.0 if c.x > 0 else -1.0                    # outer direction in x
        n = 40
        U = _resample(up, n)
        t = np.linspace(0, 1, n)
        # Upper liner: hangs from the lid margin, thick towards the outer corner.
        wmax = E["upper_width"] * W
        w = wmax * (0.18 + 0.82 * np.clip(t * 1.25, 0, 1) ** 1.4)
        w[-4:] *= np.linspace(1.0, 0.85, 4)
        bottom = U - np.array([0, 1]) * E["overlap"] * W
        top = U + np.array([0, 1]) * w[:, None]
        # Wing: continue past the outer corner, outwards and up, tapering.
        wl = E["wing_length"] * W
        ang = math.radians(E["wing_angle_deg"])
        d = np.array([out * math.cos(ang), math.sin(ang)])
        m = 8
        tw = np.linspace(0, 1, m + 1)[1:]
        wc = U[-1] + d[None] * (tw[:, None] * wl)
        hw = w[-1] * (1 - tw) ** 0.8
        wing_bot = wc - np.array([0, 1]) * hw[:, None] * 0.25
        wing_top = wc + np.array([0, 1]) * hw[:, None] * 0.75
        left = list(bottom) + list(wing_bot)
        right = list(top) + list(wing_top)
        if out < 0:
            left, right = right, left
        ink.strip(left, right, INK, extra=0.0002)
        # Lashes: clumped strokes from the top of the liner, outer 55%.
        for k in range(E["lash_count"]):
            f = 0.62 + 0.38 * (k + 0.5) / E["lash_count"]
            i = min(int(f * (n - 1)), n - 1)
            root = top[i]
            L = E["lash_length"] * W * (0.65 + 0.6 * f)
            a = math.radians(95 - 80 * f)                 # more sideways towards the outer corner
            dirv = np.array([out * math.cos(a), math.sin(a)])
            curve = np.array([out * 0.5, -0.3]) * L
            ss = np.linspace(0, 1, 7)
            pts = root[None] + dirv[None] * (ss[:, None] * L) + curve[None] * (ss[:, None] ** 2)
            ink.stroke(pts, E["lash_width"] * W * (1 - ss) ** 0.9 + 1e-5, INK, extra=0.0003)
        # Lower liner: thin, outer part only, plus a few short lashes.
        Lo = _resample(lo, n)
        a0 = int(E["lower_start"] * (n - 1))
        seg = Lo[a0:]
        tt = np.linspace(0, 1, len(seg))
        ink.stroke(seg, E["lower_width"] * W * np.sin(np.pi * np.clip(tt * 0.85 + 0.15, 0, 1)) + 1e-5, INK)
        for k in range(E["lower_lash_count"]):
            f = (k + 0.6) / E["lower_lash_count"]
            root = seg[int(f * (len(seg) - 1))]
            L = E["lower_lash_length"] * W
            dirv = np.array([out * 0.45, -1.0])
            dirv /= np.linalg.norm(dirv)
            ss = np.linspace(0, 1, 5)
            pts = root[None] + dirv[None] * (ss[:, None] * L)
            ink.stroke(pts, E["lash_width"] * 0.6 * W * (1 - ss) + 1e-5, INK)
        # Lid crease: the margin lifted, middle part only.
        cr = U[int(0.2 * n):int(0.88 * n)] + np.array([0, 1]) * E["crease_height"] * W
        tc = np.linspace(0, 1, len(cr))
        ink.stroke(cr, E["crease_width"] * W * np.sin(np.pi * tc) + 1e-5, CREASE)
        lm[side + "_open"] = Vector((float(W), 0, float(up[:, 1].max() - lo[:, 1].min())))
    mats = []
    for nm, col in (("CK_ink_" + spec_id, style["eye_ink"]["liner"]), ("CK_crease_" + spec_id, style["eye_ink"]["crease"])):
        m = bpy.data.materials.get(nm) or bpy.data.materials.new(nm)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        o = nt.nodes.new("ShaderNodeOutputMaterial")
        e = nt.nodes.new("ShaderNodeEmission")
        h = col.lstrip("#")
        rgb = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
        e.inputs["Color"].default_value = tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in rgb) + (1,)
        nt.links.new(e.outputs[0], o.inputs["Surface"])
        mats.append(m)
    return ink.build("CHR_%s_eyeink" % spec_id, coll, rig, mats)
