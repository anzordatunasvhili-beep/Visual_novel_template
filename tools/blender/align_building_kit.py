"""Align the building kit in IsometricTemp2.blend to the 0.816 iso cube grid.

Kit module = 1.112 units -> scaled to one block (2 units). Columns are snapped to
the block grid, floors are stacked without gaps, and every level is snapped to
whole pixels at 64 px per block (the game's tile width). Saves a copy.
Usage: blender -b --disable-autoexec <file> --python align_iso.py -- <out.blend> <preview_dir>
"""
import bpy, sys, os, math
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1:]
out_blend, preview_dir = args[0], args[1]

K = 1.112                 # kit module width
S = 2.0 / K               # kit -> block scale
PX_PER_Z = 64.0 / (2.0 * math.sqrt(2.0)) * math.cos(math.radians(30))   # screen px per world Z unit at 64 px/block
TARGET = Vector((3.0, -1.0, 0.0))   # facade left edge / wall plane / ground, next to the cube

objs = {o.name: o for o in bpy.data.objects}
log = []


def bb(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))


def move(name, d):
    o = objs[name]
    o.matrix_world = Matrix.Translation(d) @ o.matrix_world


def zdelta_bottom(name, z):
    return z - bb(objs[name])[0].z


def zdelta_origin(name, z):
    return z - objs[name].matrix_world.translation.z


parts = [o.name for o in bpy.data.objects if o.type == "MESH" and o.name != "Cube"]
gx0 = bb(objs["bottom floor front.003"])[0].x   # facade grid origin (kit units)
plane_y = -2.323                                 # the wall plane all parts share

# ---- 1. X: snap columns to the module grid (kit units) ----------------------------
def module_center(c):
    return gx0 + K * (math.floor((c - gx0) / K) + 0.5)

dx = {}
wide = []
for n in parts:
    mn, mx = bb(objs[n])
    w = mx.x - mn.x
    if w >= 0.9 * K:
        c = (mn.x + mx.x) / 2
        mods = round(w / K)
        if mods >= 2 and abs(w - mods * K) < 0.05:
            target = gx0 + K * round((mn.x - gx0) / K)      # multi-module: snap left edge
            dx[n] = target - mn.x
        else:
            dx[n] = module_center(c) - c
        wide.append(n)
for n in parts:
    if n in dx:
        continue
    mn, mx = bb(objs[n])
    best, best_ov = None, -1.0
    for wn in wide:
        wmn, wmx = bb(objs[wn])
        ov = min(mx.x, wmx.x) - max(mn.x, wmn.x)
        if ov > best_ov and wn != "bottom floor front.003":
            best, best_ov = wn, ov
    dx[n] = dx[best] if best else 0.0
for n in parts:
    move(n, Vector((dx[n], 0, 0)))
    if abs(dx[n]) > 1e-4:
        log.append(f"x  {n}: {dx[n]:+.3f} kit units")

# ---- 2. Z: stack the floors (kit units) ------------------------------------------
H_GROUND = bb(objs["bottom floor front.003"])[1].z - bb(objs["bottom floor front.003"])[0].z   # 2.041
H_UPPER = 1.639
L1 = H_GROUND
L2 = L1 + H_UPPER
cornice_top_above_origin = bb(objs["roof decor.007"])[1].z - objs["roof decor.007"].matrix_world.translation.z
L3 = L2 + cornice_top_above_origin
H_SLOPE = bb(objs["roof corner.016"])[1].z - bb(objs["roof corner.016"])[0].z
L4 = L3 + H_SLOPE


def snap_level(l):
    """Snap a level (kit units) so that after scaling it lands on a whole pixel."""
    return round(l * S * PX_PER_Z) / (S * PX_PER_Z)
L1, L2, L3, L4 = snap_level(L1), snap_level(L2), snap_level(L3), snap_level(L4)

dz = {}
for n in ["bottom floor front.003", "side wall low.003", "side wall.009", "side wall.008"]:
    dz[n] = zdelta_bottom(n, 0.0)                       # ground floor stands on the ground
for n in ["door rounded.001", "window square.006", "window square.007", "window triangle.003"]:
    dz[n] = zdelta_origin(n, L1)                        # origin = floor line
dz["concrete ledge.001"] = zdelta_bottom("concrete ledge.001", L1)   # band on top of the ground floor
for n in ["roof decor.007", "top part backup.001"]:
    dz[n] = zdelta_origin(n, L2)                        # origin = top of the wall
dz["roof decor middle.001"] = zdelta_bottom("roof decor middle.001", bb(objs["roof decor.007"])[0].z + dz["roof decor.007"])
for n in ["roof corner.016", "roof panel.003", "roof edge detailed.007"]:
    dz[n] = zdelta_bottom(n, L3)                        # slope starts on the cornice
dz["flat roof centre.001"] = zdelta_bottom("flat roof centre.001", L4)
for n in ["flat roof edge.004", "flat roof corner.007"]:
    dz[n] = zdelta_bottom(n, L4)
for n in parts:
    d = dz.get(n, 0.0)
    move(n, Vector((0, 0, d)))
    if abs(d) > 1e-4:
        log.append(f"z  {n}: {d:+.3f} kit units")

# ---- 3. Scale kit -> blocks around the facade origin and place next to the cube ----
pivot = Vector((gx0, plane_y, 0.0))
M = Matrix.Translation(TARGET) @ Matrix.Diagonal(Vector((S, S, S, 1.0))) @ Matrix.Translation(-pivot)
for n in parts:
    objs[n].matrix_world = M @ objs[n].matrix_world

# ---- 4. Levels were snapped to whole pixels (64 px / block) before stacking ------
levels = {"ground": 0.0, "upper floor": L1 * S, "cornice/wall top": L2 * S, "roof slope": L3 * S, "flat roof": L4 * S}

log.append("")
log.append(f"scale {S:.5f} (kit module {K} -> 1 block = 2 units)")
for k, v in levels.items():
    log.append(f"level {k:18s} z={v:7.3f}  = {v / 1.632:5.3f} blocks = {v * PX_PER_Z:6.1f} px at 64 px/block")
log.append("")
for n in sorted(parts):
    mn, mx = bb(objs[n])
    log.append(f"{n:24s} x {mn.x:7.3f}..{mx.x:7.3f}  y {mn.y:7.3f}..{mx.y:7.3f}  z {mn.z:7.3f}..{mx.z:7.3f}")
with open(os.path.join(preview_dir, "align_log.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(log))

bpy.ops.wm.save_as_mainfile(filepath=out_blend, copy=True)

# ---- Preview renders (not saved into the file) -----------------------------------
sc = bpy.context.scene
cam_src = sc.camera
sc.render.film_transparent = True
sun = bpy.data.lights.new("PreviewSun", "SUN")
sun.energy = 3.0
sun_o = bpy.data.objects.new("PreviewSun", sun)
sc.collection.objects.link(sun_o)
sun_o.rotation_euler = (math.radians(50), 0, math.radians(-30))


def overview(name, center, ortho, res):
    cam = cam_src.copy(); cam.data = cam_src.data.copy()
    sc.collection.objects.link(cam)
    d = cam_src.matrix_world.to_quaternion() @ Vector((0, 0, -1))
    cam.location = center - d * 20.0
    cam.data.ortho_scale = ortho
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = os.path.join(preview_dir, name + ".png")
    bpy.ops.render.render(write_still=True)

overview("after", Vector((8.0, 0.0, 5.5)), 24.0, (1400, 1000))
