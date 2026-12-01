"""Style warp: reshapes the MPFB head towards the house illustration style,
beyond what MPFB's sliders allow. Runs after MPFB targets and BEFORE the rig
and the eye / lash / brow assets are fitted, so all of them follow.

Operations (style.json "face_warp", landmark-relative, smooth falloffs):
  eyes   - enlarge each eye region around the eye joint (eyeball helpers too)
  jaw    - narrow the lower face towards a pointed chin
  nose   - shrink the nose around its tip
  mouth  - narrow the mouth / fuller lips
The result is stored as shape key "CK_style" (value 1).
"""
import bpy
import numpy as np


def _smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def _group_centroid(body, co, name):
    g = body.vertex_groups.get(name)
    if g is None:
        return None
    idx = [v.index for v in body.data.vertices if any(e.group == g.index and e.weight > 0.5 for e in v.groups)]
    return co[idx].mean(axis=0) if idx else None


def mix_positions(body):
    """Positions with all shape keys mixed (no modifiers)."""
    states = [(m, m.show_viewport) for m in body.modifiers]
    for m, _ in states:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    me = ev.to_mesh()
    co = np.array([tuple(v.co) for v in me.vertices], np.float64)
    ev.to_mesh_clear()
    for m, s in states:
        m.show_viewport = s
    return co


def warp(body, W):
    co = mix_positions(body)
    new = co.copy()
    el, er = _group_centroid(body, co, "joint-l-eye"), _group_centroid(body, co, "joint-r-eye")
    mouth = _group_centroid(body, co, "joint-mouth")
    neck = _group_centroid(body, co, "joint-neck")
    eye_z = (el[2] + er[2]) / 2
    front_y = el[1]
    head = co[:, 2] > neck[2] + 0.02
    # --- eyes: scale around each eye centre (x / z more than depth)
    s, r = W["eye_scale"], W["eye_radius"]
    for c in (el, er):
        d = new - c
        dist = np.linalg.norm(d * np.array([1.0, 0.6, 1.0]), axis=1)
        w = 1.0 - _smooth(r * 0.45, r, dist)
        k = 1.0 + (s - 1.0) * w
        new = c + d * np.stack([k, 1.0 + (k - 1.0) * 0.5, k], 1)
    # --- eye lift: a longer mid-face
    lift = W.get("eye_lift", 0.0)
    if lift:
        for c in (el, er):
            dist = np.linalg.norm((co - c) * np.array([1.0, 0.6, 1.0]), axis=1)
            new[:, 2] += lift * (1.0 - _smooth(r * 0.6, r * 1.6, dist))
    # --- eye spacing: push the eye regions apart
    sp = W.get("eye_spread", 0.0)
    if sp:
        for c, sign in ((el, 1.0), (er, -1.0)):
            dist = np.linalg.norm((co - c) * np.array([1.0, 0.6, 1.0]), axis=1)
            w = 1.0 - _smooth(r * 0.5, r * 1.3, dist)
            new[:, 0] += sign * sp * w
    # --- nose: shrink around the nose
    nose_z = eye_z - (eye_z - mouth[2]) * 0.62
    nc = np.array([0.0, front_y - 0.03, nose_z])
    d = new - nc
    dist = np.linalg.norm(d * np.array([1.0, 0.5, 1.0]), axis=1)
    w = (1.0 - _smooth(0.008, W["nose_radius"], dist)) * head
    ns = W["nose_scale"]
    new = new + d * (np.stack([np.full(len(d), ns - 1), np.full(len(d), (ns - 1) * 0.6), np.full(len(d), ns - 1)], 1) * w[:, None])
    # --- mouth: narrower
    mc = np.array([0.0, front_y - 0.02, mouth[2]])
    d = new - mc
    dist = np.linalg.norm(d * np.array([0.8, 0.5, 1.4]), axis=1)
    w = (1.0 - _smooth(0.01, 0.028, dist)) * head
    new[:, 0] = new[:, 0] - d[:, 0] * (1 - W["mouth_width"]) * w
    # --- jaw: narrow the lower face towards the chin (front half of the head)
    z = co[:, 2]
    low = _smooth(mouth[2] + 0.012, mouth[2] - 0.035, z) * (z > neck[2] + 0.005)    # 0 above the mouth -> 1 at chin
    front = 1.0 - _smooth(front_y + 0.06, front_y + 0.12, co[:, 1])
    k = 1.0 - (1.0 - W["jaw_width"]) * low * front
    new[:, 0] = new[:, 0] * k
    # chin a touch longer and forward
    chin = low * front * (np.abs(co[:, 0]) < 0.04)
    new[:, 2] -= W.get("chin_drop", 0.0) * chin * _smooth(mouth[2], mouth[2] - 0.03, z)
    # shorter lower face: lift everything below the nose towards it
    short = W.get("lower_face_lift", 0.0)
    if short:
        nb = eye_z - (eye_z - mouth[2]) * 0.65
        f = _smooth(nb, mouth[2] - 0.03, z) * (z > neck[2] - 0.02) * front
        new[:, 2] += short * f
    # --- store as a shape key relative to the basis
    me = body.data
    basis = np.array([tuple(v.co) for v in me.shape_keys.key_blocks[0].data]) if me.shape_keys else co
    key = body.shape_key_add(name="CK_style", from_mix=False)
    target = basis + (new - co)
    key.data.foreach_set("co", target.astype(np.float32).ravel())
    key.value = 1.0
    return key
