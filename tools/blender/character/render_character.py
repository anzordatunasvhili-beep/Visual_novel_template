"""Renders a built character with the house style.

    blender -b <workspace.blend> --python tools/blender/character/render_character.py -- <id> <out_dir> [preset ...]

Presets: bust (VN portrait, 1024 x 1280), face (close-up), full (full body).
Other characters in the workspace are hidden while rendering.
"""
import bpy, sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mathutils import Vector
import charkit as ck

args = sys.argv[sys.argv.index("--") + 1:]
cid, out_dir = args[0], args[1]
presets = [p for p in args[2:] if p != "nohair"] or ["bust"]
NOHAIR = "nohair" in args[2:]
os.makedirs(out_dir, exist_ok=True)
ck.studio()
for c in bpy.context.scene.collection.children:
    if c.name.startswith("CHR_"):
        c.hide_render = c.name != "CHR_" + cid
coll = bpy.data.collections["CHR_" + cid]
body = bpy.data.objects["CHR_%s_body" % cid]
lm = {k: Vector(v) for k, v in body["ck_landmarks"].items()}
gpo = bpy.data.objects["CK_Lines_" + coll.name]
rig = bpy.data.objects["CHR_%s_rig" % cid]
ck.pose(rig, "relaxed")
hair = bpy.data.objects.get("CHR_%s_hair" % cid)
if hair is not None:
    hair.hide_render = NOHAIR
top = lm["top"].z
if hair and not NOHAIR:
    top = max(top, max((hair.matrix_world @ Vector(b)).z for b in hair.bound_box))
eye_z = (lm["eye_l"].z + lm["eye_r"].z) / 2

FRAMES = {
    # name: (top, bottom, resolution, focal)
    "bust": (top + 0.02, (lm["clav_l"].z + lm["clav_r"].z) / 2 + 0.005, (1024, 1280), 85.0),
    "face": (top + 0.01, lm["jaw"].z - 0.06, (1024, 1024), 100.0),
    "full": (top + 0.04, -0.02, (1024, 2048), 60.0),
    "eyes": (eye_z + 0.03, eye_z - 0.03, (1600, 800), 135.0),
}
for p in presets:
    t, b, res, f = FRAMES[p]
    mpp = ck.frame_camera(lm, t, b, res, focal=f)
    ck.set_line_width(gpo, mpp)
    bpy.context.scene.render.filepath = os.path.join(out_dir, "%s_%s.png" % (cid, p))
    bpy.ops.render.render(write_still=True)
    print("rendered", p)
