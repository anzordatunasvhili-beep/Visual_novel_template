"""Drawn-style hair for the character kit.

A hairstyle is a handful of parameters (spec "hair" -> "style"). Locks are
grown over the character's real head (a BVH of the rest-pose body):

* part locks:   rooted along the parting, flowing to either side, then
                falling with gravity past the face to the target length;
* crown/back:   rooted around the crown, flowing down the back;
* under layer:  a shorter inner layer for volume (fills gaps);
* bangs:        rooted along the front hairline, flowing over the forehead,
                ending around the brows / eyes with jagged tips;
* strays:       a few thin single strands for a sketchy silhouette.

Each lock becomes a tapered, slightly cupped ribbon (UV: u across, v from
root to tip) with a per-lock random attribute. The material draws strand
lines and broken highlight streaks on top of the shared CK_Toon shading, and
Line Art outlines every lock - like the locks of a painted portrait.
"""
import bpy, bmesh, math, random
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
import charkit as ck

DEFAULT_STYLE = {
    "part": 0.004,            # x of the parting (m), + = character's left
    "length": 0.0,            # end height above the clavicles (m); negative = longer
    "offset": 0.013,          # outer layer distance from the scalp (m)
    "width": 0.034,           # lock width (m)
    "part_roots": 15,         # roots along the parting (two locks each)
    "back_locks": 16,
    "under_locks": 22,
    "side_locks": 5,          # per side, framing the face over the ears
    "bangs": 22, "bang_length": 0.008, "bang_spread": 50, "bang_gap": 0.2,
    "flip": 0.45,             # outward flick at the ends
    "volume": 0.012,          # extra puff as the hair falls past the cheeks (m)
    "messy": 0.35,
    "strays": 8,
    "seed": 3,
}


class Head:
    def __init__(self, body, lm):
        co = ck._rest_positions(body)
        states = [(m, m.show_viewport) for m in body.modifiers]
        for m, _ in states:
            m.show_viewport = m.type in ("MASK", "SUBSURF")
        dg = bpy.context.evaluated_depsgraph_get()
        ev = body.evaluated_get(dg)
        me = ev.to_mesh()
        self.bvh = BVHTree.FromPolygons([v.co.copy() for v in me.vertices], [tuple(p.vertices) for p in me.polygons])
        ev.to_mesh_clear()
        for m, s in states:
            m.show_viewport = s
        e = (lm["eye_l"] + lm["eye_r"]) / 2
        self.top = lm["top"].z
        self.centre = Vector((0.0, e.y + 0.085, e.z + 0.012))
        self.radius = self.top - self.centre.z
        self.eye = e
        self.lm = lm

    def sphere(self, az, el):
        """Point on the head's bounding sphere: az 0 = front (-Y), + towards +X."""
        a, b = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(b), -math.cos(a) * math.cos(b), math.sin(b)))
        return self.centre + d * self.radius * 1.3

    def surface(self, az, el):
        """Ray from outside towards the centre: the scalp point."""
        o = self.sphere(az, el)
        h = self.bvh.ray_cast(o, (self.centre - o).normalized())
        return h[0] if h[0] is not None else self.centre + (o - self.centre) / 1.3

    def push_out(self, p, off):
        loc, nrm, _, dist = self.bvh.find_nearest(p)
        if loc is None:
            return p, Vector((0, 0, 1))
        d = p - loc
        out = d.normalized() if d.length > 1e-7 else nrm
        if d.dot(nrm) < 0:          # inside the body
            out = nrm
            return loc + nrm * off, out
        if d.length < off:
            return loc + out * off, out
        return p, out


def grow(head, root, direction, off, end_z, rng, messy, flip, ds=0.0035, max_len=0.6, gravity=0.16, volume=0.0):
    """Path of one lock from root: hugs the head (offset `off`, growing by
    `volume` over the first 12 cm of drop) then falls."""
    p, _ = head.push_out(root, off)
    z0 = p.z
    d = Vector(direction).normalized()
    pts = [p.copy()]
    wob = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * messy * 0.08
    L = 0.0
    while L < max_len:
        d = (d + Vector((0, 0, -gravity)) + wob * 0.15).normalized()
        q = p + d * ds
        q0 = q.copy()
        q, nrm = head.push_out(q, off + volume * min(1.0, max(0.0, (z0 - q.z) / 0.12)))
        if q.z < head.lm["jaw"].z - 0.03 and (q - q0).length > 1e-5:
            break                    # resting on the shoulders: end here
        d = (q - p).normalized() if (q - p).length > 1e-7 else d
        p = q
        pts.append(p.copy())
        L += ds
        if p.z < end_z:
            break
    pts = np.array([tuple(v) for v in pts])
    if len(pts) > 5:
        sm = pts.copy()
        sm[1:-1] = (pts[:-2] + 2 * pts[1:-1] + pts[2:]) / 4
        pts = sm
    # Ends flick outwards (away from the head axis) over the last 25%.
    n = len(pts)
    if flip and n > 6:
        k0 = int(n * 0.6)
        amt = rng.uniform(0.5, 1.3)          # one flick strength per lock
        for i in range(k0, n):
            t = (i - k0) / max(n - 1 - k0, 1)
            r = np.array([pts[i, 0], pts[i, 1] - head.centre.y, 0.0])
            r /= max(np.linalg.norm(r), 1e-6)
            pts[i] += (r * 0.8 + np.array([0, 0, 0.35])) * flip * 0.022 * t * t * amt
    return pts


def ribbon(head, pts, width, rng, cols=5, cup=0.35, root_narrow=0.55):
    """Cross sections of a tapered, cupped ribbon along pts."""
    pts = np.asarray(pts)
    n = len(pts)
    T = np.gradient(pts, axis=0)
    T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9)
    s = np.linspace(0, 1, n)
    taper = (root_narrow + (1 - root_narrow) * np.clip(s / 0.15, 0, 1)) * (1 - s ** 3.0) ** 0.8
    taper = np.maximum(taper, 0.02)
    w = width * taper
    Ns = []
    for i in range(n):
        p = Vector(pts[i])
        loc, nrm, _, dist = head.bvh.find_nearest(p)
        radial = Vector((p.x, p.y - head.centre.y, 0)).normalized()
        if loc is None or dist > 0.03:
            N = radial
        else:
            N = (p - loc).normalized() if (p - loc).length > 1e-6 else nrm
            N = N.lerp(radial, min(1.0, dist / 0.03))
        Ns.append(np.array(N))
    Ns = np.array(Ns)
    k = 7                                     # smooth the frame: no twisting / crumpling
    pad = np.pad(Ns, ((k, k), (0, 0)), mode="edge")
    Ns = np.array([pad[i:i + 2 * k + 1].mean(axis=0) for i in range(n)])
    rows = []
    for i in range(n):
        p = Vector(pts[i])
        N = Vector(Ns[i]).normalized()
        t = Vector(T[i])
        side = t.cross(N).normalized()
        N = side.cross(t).normalized()
        row = []
        for u in np.linspace(-1, 1, cols):
            row.append(p + side * (u * w[i]) + N * (cup * (1 - u * u) * w[i] * 0.5))
        rows.append(row)
    return rows


class HairMesh:
    def __init__(self):
        self.v, self.f, self.uv, self.lock = [], [], [], []
        self.nl = 0

    def add(self, rows, depth=0.0):
        """depth 0 = outer layer .. 1 = deepest (drawn darker)."""
        base = len(self.v)
        cols = len(rows[0])
        n = len(rows)
        r = min(0.999, depth * 0.6 + random.random() * 0.4)
        for i, row in enumerate(rows):
            for j, p in enumerate(row):
                self.v.append(tuple(p))
                self.uv.append((j / (cols - 1), i / max(n - 1, 1)))
                self.lock.append(r)
        for i in range(n - 1):
            for j in range(cols - 1):
                a = base + i * cols + j
                self.f.append((a, a + 1, a + 1 + cols, a + cols))
        self.nl += 1

    def build(self, name, coll, rig, mat):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.v, [], self.f)
        uvl = me.uv_layers.new(name="UVMap")
        for poly in me.polygons:
            for li in poly.loop_indices:
                uvl.data[li].uv = self.uv[me.loops[li].vertex_index]
        a = me.attributes.new("ck_lock", "FLOAT", "POINT")
        a.data.foreach_set("value", self.lock)
        for p in me.polygons:
            p.use_smooth = True
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        coll.objects.link(ob)
        so = ob.modifiers.new("Thickness", "SOLIDIFY")
        so.thickness = 0.0012
        so.offset = -1.0
        vg = ob.vertex_groups.new(name="mixamorig:Head")
        vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
        arm = ob.modifiers.new("Armature", "ARMATURE")
        arm.object = rig
        return ob


def hair_material(spec):
    h = spec.get("hair", {})
    m, N = ck.new_material("CK_hair_%s" % spec["id"])
    out = N.n("ShaderNodeOutputMaterial")
    base = ck.srgb(h.get("color", "#93452f"))
    shadow = ck.srgb(h.get("shadow", "#5e2a22"))
    high = ck.srgb(h.get("highlight", "#c4704f"))
    line = ck.srgb(h.get("line", "#3e1a15"))
    uv = N.sep(N.n("ShaderNodeUVMap", uv_map="UVMap").outputs["UV"])
    u, v = uv[0], uv[1]
    lock = N.attr("ck_lock").outputs["Fac"]
    # Per-lock variation: some locks a touch darker.
    col = N.mixc(base, shadow, N.math("MULTIPLY", N.math("POWER", lock, 1.6), 0.75))
    # Strand lines: a few thin dark lines along each lock, broken along v.
    c1 = N.n("ShaderNodeCombineXYZ")
    N.link(N.math("ADD", N.math("MULTIPLY", u, 6.0), N.math("MULTIPLY", lock, 37.0)), c1.inputs[0])
    N.link(N.math("MULTIPLY", v, 0.25), c1.inputs[1])
    nz = N.n("ShaderNodeTexNoise", noise_dimensions="2D")
    nz.inputs["Scale"].default_value = 1.0
    nz.inputs["Detail"].default_value = 1.0
    N.link(c1.outputs[0], nz.inputs["Vector"])
    lines = N.math("SUBTRACT", 1.0, N.smooth(N.math("ABSOLUTE", N.math("SUBTRACT", nz.outputs["Fac"], 0.5)), 0.0, 0.035))
    brk = N.n("ShaderNodeTexNoise", noise_dimensions="2D")
    brk.inputs["Scale"].default_value = 3.0
    c2 = N.n("ShaderNodeCombineXYZ")
    N.link(N.math("MULTIPLY", lock, 50.0), c2.inputs[0])
    N.link(N.math("MULTIPLY", v, 4.0), c2.inputs[1])
    N.link(c2.outputs[0], brk.inputs["Vector"])
    lines = N.math("MULTIPLY", lines, N.smooth(brk.outputs["Fac"], 0.42, 0.5))
    # Highlight streaks: upper part of the lock, on the lit side only (masked below).
    c3 = N.n("ShaderNodeCombineXYZ")
    N.link(N.math("ADD", N.math("MULTIPLY", u, 9.0), N.math("MULTIPLY", lock, 91.0)), c3.inputs[0])
    N.link(N.math("MULTIPLY", v, 2.5), c3.inputs[1])
    hn = N.n("ShaderNodeTexNoise", noise_dimensions="2D")
    hn.inputs["Scale"].default_value = 1.0
    hn.inputs["Detail"].default_value = 0.0
    N.link(c3.outputs[0], hn.inputs["Vector"])
    band = N.math("MULTIPLY", N.smooth(v, 0.04, 0.12), N.math("SUBTRACT", 1.0, N.smooth(v, 0.3, 0.5)))
    streak = N.math("MULTIPLY", N.smooth(hn.outputs["Fac"], 0.55, 0.6), band)
    tint = tuple(min(1.0, s / max(b, 1e-3)) for s, b in zip(shadow[:3], base[:3])) + (1.0,)
    g = ck.toon_node(N, **{"Albedo": col, "Shadow Tint": tint, "Terminator": 0.3,
                           "Terminator Tint": ck.srgb("#ffb08f"), "Hatch Tint": ck.srgb("#8a5a50"),
                           "Deep Tint": ck.srgb("#3a2422"), "AO Strength": 0.7})
    c = g.outputs["Color"]
    c = N.mixc(c, high, N.math("MULTIPLY", streak, g.outputs["Lit"]))
    c = N.mixc(c, line, N.math("MULTIPLY", lines, 0.85))
    em = N.n("ShaderNodeEmission")
    N.link(c, em.inputs["Color"])
    N.link(em.outputs[0], out.inputs["Surface"])
    return m


def build_hair(body, rig, coll, lm, spec):
    st = dict(DEFAULT_STYLE)
    st.update(spec.get("hair", {}).get("style", {}))
    rng = random.Random(st["seed"])
    random.seed(st["seed"])
    head = Head(body, lm)
    clav = (lm["clav_l"].z + lm["clav_r"].z) / 2
    end_z = clav + st["length"]
    H = HairMesh()
    off, W, messy, flip = st["offset"], st["width"], st["messy"], st["flip"]
    # Part locks: along the parting from the front hairline over the crown.
    for i in range(st["part_roots"]):
        t = i / max(st["part_roots"] - 1, 1)
        el = 62 + 28 * math.sin(math.pi * t)                   # front hairline -> top -> crown
        az = 0.0 if t < 0.5 else 180.0
        root = head.surface(az, el)
        root.x = st["part"]
        for side in (1, -1):
            r = root + Vector((side * 0.004, 0, 0))
            dirn = Vector((side, 0.15 if t > 0.5 else -0.05, 0.25))
            e = end_z + rng.uniform(-0.015, 0.02) * (1 + messy)
            pts = grow(head, r, dirn, off + rng.uniform(0, 0.004), e, rng, messy, flip, volume=st["volume"])
            H.add(ribbon(head, pts, W * rng.uniform(0.8, 1.25), rng))
    # Back / crown locks.
    for i in range(st["back_locks"]):
        az = 110 + 140 * (i + 0.5) / st["back_locks"]
        root = head.surface(az, 70)
        pts = grow(head, root, Vector((math.sin(math.radians(az)) * 0.3, 1, -0.2)), off * 0.9, end_z + rng.uniform(-0.01, 0.02), rng, messy, flip)
        H.add(ribbon(head, pts, W * rng.uniform(0.9, 1.3), rng), depth=0.6)
    # Under layer: shorter, closer to the head, sides and back.
    for i in range(st["under_locks"]):
        az = 70 + 220 * (i + 0.5) / st["under_locks"]
        root = head.surface(az, 35)
        pts = grow(head, root, Vector((0, 0, -1)), off * 0.55, end_z + 0.025 + rng.uniform(0, 0.03), rng, messy, flip * 0.5)
        H.add(ribbon(head, pts, W * rng.uniform(1.0, 1.4), rng), depth=1.0)
    # Side locks framing the face, falling in front of the ears.
    for side in (1, -1):
        for i in range(st["side_locks"]):
            az = side * (55 + 40 * (i + 0.5) / st["side_locks"])
            root = head.surface(az, 64 + rng.uniform(-5, 5))
            dirn = Vector((side * 0.25, -0.2, -1))
            pts = grow(head, root, dirn, off * 1.05, end_z + rng.uniform(0.0, 0.03), rng, messy, flip, volume=st["volume"])
            H.add(ribbon(head, pts, W * rng.uniform(0.8, 1.15), rng), depth=0.3)
    # Bangs over the forehead.
    eye_z = head.eye.z
    for i in range(st["bangs"]):
        f = (i + 0.5) / st["bangs"] * 2 - 1                    # -1 .. 1
        if abs(f) < st["bang_gap"] * 0.3:
            continue
        az = f * st["bang_spread"]
        root = head.surface(az * 0.6, 72)
        dirn = Vector((math.sin(math.radians(az)) * 0.5, -1.0, -0.35))
        e = eye_z + st["bang_length"] + rng.uniform(-0.006, 0.01) * (1 + messy) + abs(f) * 0.012
        pts = grow(head, root, dirn, off * 0.8, e, rng, messy, 0.0, gravity=0.22)
        H.add(ribbon(head, pts, W * rng.uniform(0.35, 0.6), rng, cup=0.1, root_narrow=0.9), depth=0.15)
    # Strays: thin single strands.
    for i in range(st["strays"]):
        az = rng.choice((-1, 1)) * rng.uniform(65, 160)          # never over the face
        root = head.surface(az, rng.uniform(55, 80))
        pts = grow(head, root, Vector((math.sin(math.radians(az)), -math.cos(math.radians(az)) * 0.3, 0.2)),
                   off * 1.25, end_z + rng.uniform(-0.02, 0.04), rng, messy * 2, flip)
        H.add(ribbon(head, pts, 0.003, rng, cols=2, cup=0.0))
    add_cap(H, body, head)
    mat = hair_material(spec)
    ob = H.build("CHR_%s_hair" % spec["id"], coll, rig, mat)
    print("hair:", H.nl, "locks")
    return ob


def add_cap(H, body, head, lift=0.005):
    """A hair-coloured shell over the scalp inside the hairline, so no skin
    shows between locks. Hairline elevation (deg) goes from the forehead
    (front) round the temples to the nape (back)."""
    co = ck._rest_positions(body)
    me = body.data
    skin = ck._group_weights(body, "body", len(co)) > 0.5
    ears = ck._group_weights(body, "ears", len(co)) > 0.3
    c = head.centre
    d = co - np.array(c)
    el = np.degrees(np.arctan2(d[:, 2], np.hypot(d[:, 0], d[:, 1])))
    az = np.degrees(np.arctan2(d[:, 0], -d[:, 1]))
    line = 40 + 12 * np.cos(np.radians(az)) - 32 * (1 - np.cos(np.radians(az))) * 0.5
    inside = skin & ~ears & (el > line) & (np.linalg.norm(d, axis=1) < head.radius * 1.6)
    nrm = np.zeros_like(co)
    for p in me.polygons:
        for vi in p.vertices:
            nrm[vi] += np.array(p.normal)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    faces = [p for p in me.polygons if all(inside[v] for v in p.vertices)]
    used = sorted({v for p in faces for v in p.vertices})
    remap = {}
    base = len(H.v)
    for k, v in enumerate(used):
        remap[v] = base + k
        p = co[v] + nrm[v] * lift
        H.v.append(tuple(p))
        H.uv.append((0.5, 0.6))
        H.lock.append(0.8)
    for p in faces:
        H.f.append(tuple(remap[v] for v in p.vertices))
