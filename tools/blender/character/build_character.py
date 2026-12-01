"""Builds (or rebuilds) one character into the character workspace .blend.

    blender -b <workspace.blend> --python tools/blender/character/build_character.py -- <spec.json>

The character lands in collection CHR_<id> (body, rig, eyes, lashes, brows,
hair, its line art); the shared studio (key light, camera) in CK_Studio.
Landmarks are stored on the body as custom property "ck_landmarks" for the
render script. The .blend is saved in place.
"""
import bpy, sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import charkit as ck
import eyekit
import hairkit

spec_path = sys.argv[sys.argv.index("--") + 1]
spec = json.load(open(spec_path, encoding="utf-8"))
ck.studio()
coll = ck.character_collection(spec["id"])
body, rig, assets = ck.build_body(spec, coll)
lm = ck.store_skin_attributes(body)
ck.apply_materials(spec, body, assets, lm)
body["ck_landmarks"] = {k: list(v) for k, v in lm.items()}
body["ck_spec"] = json.dumps(spec)
if "Eyes" in assets:
    ck.pose(rig, "")
    ink = eyekit.build_eye_ink(body, assets["Eyes"], rig, coll, lm, ck.STYLE, spec["id"])
    body["ck_landmarks"] = {k: list(v) for k, v in lm.items()}
if "style" in spec.get("hair", {}):
    ck.pose(rig, "")
    hairkit.build_hair(body, rig, coll, lm, spec)
gpo = ck.lineart(coll)
ck.set_usage([assets[k] for k in ("Eyes",) if k in assets], "OCCLUSION_ONLY")
ck.set_usage([assets[k] for k in ("Eyelashes", "Eyebrows") if k in assets], "EXCLUDE")
bpy.ops.wm.save_mainfile()
print("built", spec["id"], {k: [round(x, 3) for x in v] for k, v in lm.items()})
