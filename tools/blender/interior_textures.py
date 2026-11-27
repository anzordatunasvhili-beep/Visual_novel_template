"""Fixes the texture links of the interior kits in IsometricTemp3.blend.

* Castle dungeon kit: every material pointed at a missing checker image. Each
  one is linked to <tex_dir>/dungeon_UV_<material>_BaseColor.png (plus the
  emissive and opacity maps where the kit has them).
* Furniture pack: materials that pointed at a missing .psd use the pack's
  palette image ("Cartoon Color.png", same UV layout).
* "Brick Wall" (missing Brick_1.png) gets a procedural brick texture.

Used by build_interiors.py, or on its own to save a fixed copy:
    blender -b --disable-autoexec IsometricTemp3.blend --python tools/blender/interior_textures.py -- <tex_dir> <palette.png> <out.blend>
"""
import bpy
import os
import sys

DUNGEON = ["barrel", "base", "box", "chest", "coin", "columns", "glass", "stone_decorations",
           "stool", "stuff", "sword", "table", "walls"]


def _img(path):
    for im in bpy.data.images:
        if os.path.normcase(bpy.path.abspath(im.filepath)) == os.path.normcase(path):
            im.reload()
            return im
    return bpy.data.images.load(path)


def _principled(m):
    for n in m.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            return n
    return None


def _set_tex(m, path, socket="Base Color", non_color=False):
    nt = m.node_tree
    bsdf = _principled(m)
    tex = None
    for l in list(nt.links):
        if l.to_node == bsdf and l.to_socket.name == socket and l.from_node.type == "TEX_IMAGE":
            tex = l.from_node
    if tex is None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.location = (bsdf.location.x - 320, bsdf.location.y - 300 * len([n for n in nt.nodes if n.type == "TEX_IMAGE"]))
        nt.links.new(tex.outputs["Color"], bsdf.inputs[socket])
    tex.image = _img(path)
    if non_color:
        tex.image.colorspace_settings.name = "Non-Color"
    return tex


def fix(tex_dir, palette):
    done = []
    for name in DUNGEON:
        m = bpy.data.materials.get(name)
        if m is None or not m.use_nodes or _principled(m) is None:
            continue
        base = os.path.join(tex_dir, f"dungeon_UV_{name}_BaseColor.png")
        if os.path.exists(base):
            _set_tex(m, base)
            done.append(name)
        emis = os.path.join(tex_dir, f"dungeon_UV_{name}_Emissive.png")
        if os.path.exists(emis):
            _set_tex(m, emis, "Emission Color")
            _principled(m).inputs["Emission Strength"].default_value = 1.0
        opac = os.path.join(tex_dir, f"dungeon_UV_{name}_Opacity.png")
        if os.path.exists(opac):
            t = _set_tex(m, opac, "Alpha", non_color=True)
            m.node_tree.links.new(t.outputs["Color"], _principled(m).inputs["Alpha"])
            try:
                m.surface_render_method = "BLENDED"
            except Exception:
                pass
    pal = _img(palette) if palette and os.path.exists(palette) else None
    for m in bpy.data.materials:
        if not m.use_nodes:
            continue
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and n.image.filepath.lower().endswith(".psd") and pal:
                n.image = pal
                done.append(m.name)
    brick = bpy.data.materials.get("Brick Wall")
    if brick and brick.use_nodes:
        nt = brick.node_tree
        bsdf = _principled(brick)
        for n in list(nt.nodes):
            if n.type == "TEX_IMAGE":
                nt.nodes.remove(n)
        b = nt.nodes.new("ShaderNodeTexBrick")
        b.inputs["Color1"].default_value = (0.42, 0.2, 0.13, 1)
        b.inputs["Color2"].default_value = (0.5, 0.26, 0.16, 1)
        b.inputs["Mortar"].default_value = (0.62, 0.58, 0.52, 1)
        b.inputs["Scale"].default_value = 6.0
        nt.links.new(b.outputs["Color"], bsdf.inputs["Base Color"])
        done.append("Brick Wall")
    return done


if __name__ == "__main__" and "--" in sys.argv and os.path.basename(sys.argv[sys.argv.index("--python") + 1]) == "interior_textures.py":
    a = sys.argv[sys.argv.index("--") + 1:]
    print("fixed", fix(a[0], a[1]))
    bpy.ops.wm.save_as_mainfile(filepath=a[2], copy=True)
    print("saved", a[2])
