"""Face fit: bends the MPFB head so that, seen from the front, its features
land on the landmarks of a reference drawing.

Landmarks (style.json "face_fit" -> "points", or a character spec's own
"face_fit") are in FACE UNITS: origin = midpoint between the eye centres,
x to the character's left, z up, 1 unit = vertical distance eye line -> chin.
So any drawing can be measured once and applied to any head size.

Measured on the model (rest pose, before rig and assets are fitted):
  eye inner / outer corner, top / bottom of the opening  (ray cast: where the
  eyeball shows through the skin), nose tip and wings, mouth corners, top of
  the upper lip, bottom of the lower lip, chin, and the face outline (jaw /
  cheek half-width) at several heights.

The displacement between measured and target points is interpolated over the
front of the head with a 2D thin-plate spline in the front view (x, z only;
depth is kept). The eyeballs move and scale rigidly with their openings.
Stored as shape key "CK_style".
"""
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from facewarp import mix_positions, _smooth


def _weights(body, name, n):
    g = body.vertex_groups.get(name)
    w = np.zeros(n)
    if g is None:
        return w
    for v in body.data.vertices:
        for e in v.groups:
            if e.group == g.index:
                w[v.index] = e.weight
    return w


class _Surf:
    def __init__(self, co, polys_skin, polys_eye):
        vs = [Vector(c) for c in co]
        self.skin = BVHTree.FromPolygons(vs, polys_skin)
        self.eye = BVHTree.FromPolygons(vs, polys_eye)

    def eye_visible(self, x, z):
        o, d = Vector((x, -1.0, z)), Vector((0, 1, 0))
        hs, he = self.skin.ray_cast(o, d), self.eye.ray_cast(o, d)
        return he[0] is not None and (hs[0] is None or he[3] < hs[3] - 1e-5)


def _tps_kernel(r):
    with np.errstate(divide="ignore", invalid="ignore"):
        k = r * r * np.log(r)
    return np.nan_to_num(k)


def tps(P, D, Q, reg=1e-9):
    """Thin-plate spline through control points P (n,2) with displacements D
    (n,2); evaluated at Q (m,2)."""
    n = len(P)
    K = _tps_kernel(np.linalg.norm(P[:, None] - P[None], axis=2)) + np.eye(n) * reg
    Pm = np.hstack([np.ones((n, 1)), P])
    A = np.zeros((n + 3, n + 3))
    A[:n, :n], A[:n, n:], A[n:, :n] = K, Pm, Pm.T
    b = np.zeros((n + 3, 2))
    b[:n] = D
    sol = np.linalg.solve(A, b)
    w, a = sol[:n], sol[n:]
    Kq = _tps_kernel(np.linalg.norm(Q[:, None] - P[None], axis=2))
    return Kq @ w + np.hstack([np.ones((len(Q), 1)), Q]) @ a


def measure(body, co):
    import eyekit
    n = len(co)
    me = body.data
    skin_w = _weights(body, "body", n) > 0.5
    ears = _weights(body, "ears", n) > 0.3
    eye_w = (_weights(body, "helper-l-eye", n) > 0.5) | (_weights(body, "helper-r-eye", n) > 0.5)
    ps = [tuple(p.vertices) for p in me.polygons if all(skin_w[i] for i in p.vertices)]
    pe = [tuple(p.vertices) for p in me.polygons if all(eye_w[i] for i in p.vertices)]
    S = _Surf(co, ps, pe)

    def centroid(name):
        w = _weights(body, name, n) > 0.5
        return co[w].mean(axis=0)

    el, er = centroid("joint-l-eye"), centroid("joint-r-eye")
    mouth, neck = centroid("joint-mouth"), centroid("joint-neck")
    eye_z = (el[2] + er[2]) / 2
    eye_y = el[1]
    m = {"eye_z": eye_z, "eye_y": eye_y, "neck_z": neck[2], "eye_l": el, "eye_r": er}
    for side, c in (("l", el), ("r", er)):
        up, lo = eyekit.lid_outline(S, Vector(c))
        i = int(np.argmin(np.abs(up[:, 0] - c[0])))
        m["eye_" + side] = {"inner": (up[0] + lo[0]) / 2, "outer": (up[-1] + lo[-1]) / 2,
                            "top": up[i], "bottom": lo[i], "width": abs(up[-1, 0] - up[0, 0]), "centre": c}
    lips = _weights(body, "lips", n) > 0.5
    L = co[lips]
    m["mouth_l"] = L[np.argmax(L[:, 0])][[0, 2]]
    m["mouth_r"] = L[np.argmin(L[:, 0])][[0, 2]]
    mid = L[np.abs(L[:, 0]) < 0.004]
    m["lip_top"] = np.array([0.0, mid[:, 2].max()])
    m["lip_bottom"] = np.array([0.0, mid[:, 2].min()])
    front = skin_w & (np.abs(co[:, 0]) < 0.004) & (co[:, 2] < eye_z) & (co[:, 2] > mouth[2])
    tip = co[front][np.argmin(co[front][:, 1])]
    m["nose_tip"] = np.array([0.0, tip[2]])
    wing = skin_w & (np.abs(co[:, 2] - (tip[2] - 0.006)) < 0.005) & (co[:, 1] < tip[1] + 0.022) & (np.abs(co[:, 0]) < 0.03)
    wx = np.abs(co[wing, 0]).max()
    m["nose_wing"] = np.array([wx, tip[2] - 0.006])
    chin_set = skin_w & (np.abs(co[:, 0]) < 0.004) & (co[:, 1] < eye_y + 0.02) & (co[:, 2] < mouth[2]) & (co[:, 2] > neck[2])
    m["chin"] = np.array([0.0, co[chin_set, 2].min()])
    m["U"] = eye_z - m["chin"][1]
    m["skin"], m["ears"] = skin_w, ears
    return m


def half_width(co, m, z, tol=0.0025):
    sel = m["skin"] & ~m["ears"] & (np.abs(co[:, 2] - z) < tol) & (co[:, 1] < m["eye_y"] + 0.06)
    return float(np.abs(co[sel, 0]).max()) if sel.any() else None


def fit(body, F):
    co = mix_positions(body)
    m = measure(body, co)
    U, ez = m["U"], m["eye_z"]
    T = F["points"]

    def tgt(p):
        return np.array([p[0] * U, ez + p[1] * U])

    P, D = [], []

    def add(cur, target):
        P.append(np.asarray(cur, float))
        D.append(np.asarray(target, float) - np.asarray(cur, float))

    for side, sx in (("l", 1.0), ("r", -1.0)):
        e = m["eye_" + side]
        for key in ("inner", "outer", "top", "bottom"):
            tx, tz = T["eye_" + key]
            add(e[key], tgt((sx * tx, tz)))
        add(m["mouth_" + side], tgt((sx * T["mouth_corner"][0], T["mouth_corner"][1])))
        add(m["nose_wing"] * np.array([sx, 1]), tgt((sx * T["nose_wing"][0], T["nose_wing"][1])))
        for zn, hw in T["jaw"]:
            z = ez + zn * U
            cur = half_width(co, m, z)
            if cur is not None:
                add((sx * cur, z), tgt((sx * hw, zn)))
    add(m["nose_tip"], tgt(T["nose_tip"]))
    add(m["lip_top"], tgt(T["lip_top"]))
    add(m["lip_bottom"], tgt(T["lip_bottom"]))
    add(m["chin"], tgt((0.0, -1.0)))
    # Anchors that must not move: crown, temples, below the chin.
    top = co[m["skin"], 2].max()
    for a in ((0.0, top), (0.11, ez + 0.06), (-0.11, ez + 0.06), (0.0, m["chin"][1] - 0.07),
              (0.09, m["chin"][1] - 0.06), (-0.09, m["chin"][1] - 0.06)):
        add(a, a)
    P, D = np.array(P), np.array(D)
    Q = co[:, [0, 2]]
    disp = tps(P, D, Q)
    # Only the front of the head moves (not the ears / back), fading out down the neck.
    wf = (1.0 - _smooth(m["eye_y"] + 0.045, m["eye_y"] + 0.085, co[:, 1])) * _smooth(m["neck_z"] - 0.01, m["neck_z"] + 0.03, co[:, 2])
    new = co.copy()
    new[:, 0] += disp[:, 0] * wf
    new[:, 2] += disp[:, 1] * wf
    # Eyeballs (and their lash helpers) move rigidly and scale with their opening.
    n = len(co)
    for side, sx in (("l", 1.0), ("r", -1.0)):
        e = m["eye_" + side]
        c = np.asarray(e["centre"])
        dc = tps(P, D, c[None, [0, 2]])[0]
        s = np.clip((T["eye_outer"][0] - T["eye_inner"][0]) * U / e["width"], 0.8, F.get("max_eye_scale", 1.6))
        for g in ("helper-%s-eye" % side,):
            w = _weights(body, g, n) > 0.5
            # grow mostly sideways / up-down, little in depth, and sit a touch deeper
            k = np.array([s, 1.0 + (s - 1.0) * 0.35, s])
            back = (s - 1.0) * 0.004
            new[w] = c + (co[w] - c) * k + np.array([dc[0], back, dc[1]])
    me = body.data
    basis = np.array([tuple(v.co) for v in me.shape_keys.key_blocks[0].data]) if me.shape_keys else co
    key = body.shape_key_add(name="CK_style", from_mix=False)
    key.data.foreach_set("co", (basis + (new - co)).astype(np.float32).ravel())
    key.value = 1.0
    print("face fit: U=%.4f, eye width %.4f -> %.4f, %d control points" % (
        U, m["eye_l"]["width"], (T["eye_outer"][0] - T["eye_inner"][0]) * U, len(P)))
    return key
