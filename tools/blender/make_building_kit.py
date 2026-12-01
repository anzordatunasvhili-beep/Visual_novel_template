"""Recreates IsometricTemp2.blend (the building kit in the isometric scene) from
the Grachtenhuis modular kit FBX, ready for align_building_kit.py:

    blender -b --disable-autoexec <abs>/IsometricSetup.blend --python tools/blender/make_building_kit.py -- <kit.fbx> <kit textures dir> <out IsometricTemp2.blend>

Keeps only the scene's isometric camera, imports the kit and scales it about
the origin so one kit module is 1.112 units (the size align_building_kit.py
expects: wall plane at y = -2.323), and loads the brick texture the cel
materials use.
"""
import bpy, sys, os
from mathutils import Matrix

fbx, tex_dir, out = sys.argv[sys.argv.index("--") + 1:][:3]
for o in list(bpy.data.objects):
    if o.type != "CAMERA":
        bpy.data.objects.remove(o)
before = set(bpy.data.objects)
bpy.ops.import_scene.fbx(filepath=fbx)
kit = [o for o in bpy.data.objects if o not in before]
roots = [o for o in kit if o.parent is None]
M = Matrix.Diagonal((1.112 / 4.788, 1.112 / 4.788, 1.112 / 4.788, 1.0))
for o in roots:
    o.matrix_world = M @ o.matrix_world
bpy.context.view_layer.update()
for f in os.listdir(tex_dir):
    if f.endswith(".png") and not any(i.filepath.endswith(f) for i in bpy.data.images):
        bpy.data.images.load(os.path.join(tex_dir, f))
# The FBX links its own copies of the textures (paths that don't resolve here):
# drop them so the build script finds the brick texture loaded above.
for i in list(bpy.data.images):
    if i.source == "FILE" and not os.path.normcase(os.path.abspath(bpy.path.abspath(i.filepath))).startswith(os.path.normcase(os.path.abspath(tex_dir))):
        bpy.data.images.remove(i)
bpy.ops.mesh.primitive_cube_add(size=2.0, location=(1.0, 1.0, 1.0))
bpy.context.active_object.name = "Cube"
print("kit objects", len(kit), [o.name for o in kit][:30])
print("images", [i.name for i in bpy.data.images])
bpy.ops.wm.save_as_mainfile(filepath=out, copy=True)
