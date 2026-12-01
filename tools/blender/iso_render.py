"""Shared rendering helpers for the IsometricSetup.blend pipelines
(build_interior_pack.py, build_icons.py). Same look and camera as
build_interiors.py: the scene's isometric camera (1 tile = 2 x 2 Blender
units = 64 px), a sun from the top left and cel materials (texture x a
3-band toon ramp), rendered at 4x and downsampled with a crisp alpha edge.

Materials can be recoloured without touching the shared palette atlas:
  * recolor=[(from_hue, to_hue, width, sat_mul, val_mul)] moves only the
    palette cells whose hue lies in a window around from_hue (hues 0..1),
    so a red banner can turn green while its wooden pole stays brown;
  * tint multiplies everything; desat 0..1 pulls colours to grey;
  * glow=(hex, strength, hue, width) makes the cells of that hue emissive
    (potion liquid, crystals).
"""
import bpy, os, math
import numpy as np
from mathutils import Vector

SS = 4
PX_PER_UNIT = 64.0 / (2.0 * math.sqrt(2.0))
K4 = PX_PER_UNIT * SS


def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


class Stage:
    """Scene setup: hides everything, EEVEE, transparent film, the sun."""

    def __init__(self, sun_energy=3.2):
        self.sc = bpy.context.scene
        sc = self.sc
        self.cam = sc.camera
        q = self.cam.matrix_world.to_quaternion()
        self.RIGHT, self.UP, self.FWD = q @ Vector((1, 0, 0)), q @ Vector((0, 1, 0)), q @ Vector((0, 0, -1))
        for o in bpy.data.objects:
            if o.type != "CAMERA":
                o.hide_render = True
        sc.render.engine = "BLENDER_EEVEE"
        sc.render.film_transparent = True
        sc.view_settings.view_transform = "Standard"
        sc.view_settings.look = "None"
        try:
            sc.eevee.taa_render_samples = 16
        except Exception:
            pass
        sc.render.image_settings.file_format = "PNG"
        sc.render.image_settings.color_mode = "RGBA"
        if sc.world is None:
            sc.world = bpy.data.worlds.new("World")
        sc.world.use_nodes = True
        bg = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
        bg.inputs[1].default_value = 0.0
        self.sun = bpy.data.objects.new("PackSun", bpy.data.lights.new("PackSun", "SUN"))
        self.sun.data.energy = sun_energy
        self.sun.data.angle = math.radians(1.0)
        sc.collection.objects.link(self.sun)
        self.sun.rotation_euler = Vector((0.6, 1.0, -1.6)).normalized().to_track_quat("-Z", "Y").to_euler()
        self._cache = {}

    # --- materials ------------------------------------------------------------

    def _sock(self, node, name, kind, out=False):
        for s in (node.outputs if out else node.inputs):
            if s.name == name and s.type == kind:
                return s
        raise KeyError(name)

    def _mix(self, nt, blend, a=None, b=None, fac=1.0):
        m = nt.nodes.new("ShaderNodeMix")
        m.data_type, m.blend_type = "RGBA", blend
        if isinstance(fac, float):
            m.inputs[0].default_value = fac
        else:
            nt.links.new(fac, m.inputs[0])
        for nm, v in (("A", a), ("B", b)):
            if v is None:
                continue
            s = self._sock(m, nm, "RGBA")
            if isinstance(v, tuple):
                s.default_value = v
            else:
                nt.links.new(v, s)
        return self._sock(m, "Result", "RGBA", True)

    def _math(self, nt, op, a, b=None, clamp=False):
        n = nt.nodes.new("ShaderNodeMath")
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = float(v)
            else:
                nt.links.new(v, n.inputs[i])
        return n.outputs[0]

    def _hue_window(self, nt, hue_out, sat_out, centre, width):
        """1 inside the circular hue window (saturated cells only), 0 outside."""
        d = self._math(nt, "SUBTRACT", hue_out, centre)
        d = self._math(nt, "ABSOLUTE", d)
        d = self._math(nt, "MINIMUM", d, self._math(nt, "SUBTRACT", 1.0, d))   # circular distance
        w = self._math(nt, "LESS_THAN", d, width)
        s = self._math(nt, "GREATER_THAN", sat_out, 0.12)
        return self._math(nt, "MULTIPLY", w, s)

    def cel(self, src, tint=None, recolor=(), desat=0.0, glow=None, flat=False, ramp=None, base=None):
        """base: a flat hex colour for untextured (procedural) meshes."""
        key = (src.name if src else "", tint, tuple(recolor), desat, glow, flat, ramp, base)
        if key in self._cache:
            return self._cache[key]
        m = bpy.data.materials.new("PackCel_%d" % len(self._cache))
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        colour = None
        if src and src.use_nodes:
            bsdf = next((n for n in src.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            for l in src.node_tree.links:
                if l.to_node == bsdf and l.from_node.type == "TEX_IMAGE" and l.from_node.image and l.to_socket.name == "Base Color":
                    tex = nt.nodes.new("ShaderNodeTexImage")
                    tex.image = l.from_node.image
                    tex.interpolation = "Closest"
                    colour = tex.outputs["Color"]
        if colour is None:
            rgb = nt.nodes.new("ShaderNodeRGB")
            rgb.outputs[0].default_value = lin(base) if base else (0.7, 0.7, 0.7, 1)
            colour = rgb.outputs[0]
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.mode = "HSV"
        nt.links.new(colour, sep.inputs[0])
        hue, sat, val = sep.outputs[0], sep.outputs[1], sep.outputs[2]
        glow_mask = None
        if glow is not None:
            glow_mask = self._hue_window(nt, hue, sat, glow[2], glow[3])
        for fh, th, wd, sm, vm in recolor:
            win = self._hue_window(nt, hue, sat, fh, wd)
            hue = self._math(nt, "ADD", hue, self._math(nt, "MULTIPLY", win, th - fh))
            hue = self._math(nt, "FLOORED_MODULO", hue, 1.0)
            sat = self._math(nt, "MULTIPLY", sat, self._math(nt, "ADD", 1.0, self._math(nt, "MULTIPLY", win, sm - 1.0)), clamp=True)
            val = self._math(nt, "MULTIPLY", val, self._math(nt, "ADD", 1.0, self._math(nt, "MULTIPLY", win, vm - 1.0)))
        if desat:
            sat = self._math(nt, "MULTIPLY", sat, 1.0 - desat)
        comb = nt.nodes.new("ShaderNodeCombineColor")
        comb.mode = "HSV"
        nt.links.new(hue, comb.inputs[0])
        nt.links.new(sat, comb.inputs[1])
        nt.links.new(val, comb.inputs[2])
        colour = comb.outputs[0]
        if tint:
            colour = self._mix(nt, "MULTIPLY", colour, lin(tint))
        if flat:
            shade = (1, 1, 1, 1)
            lit = colour
        else:
            diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
            s2r = nt.nodes.new("ShaderNodeShaderToRGB")
            rmp = nt.nodes.new("ShaderNodeValToRGB")
            rmp.color_ramp.interpolation = "CONSTANT"
            e = rmp.color_ramp.elements
            lo, mid, hi = ramp or ((0.52, 0.52, 0.62), (0.8, 0.79, 0.82), (1.05, 1.02, 0.97))
            e[0].position, e[0].color = 0.0, lo + (1,)
            e[1].position, e[1].color = 0.2, mid + (1,)
            n = e.new(0.62)
            n.color = hi + (1,)
            nt.links.new(diff.outputs["BSDF"], s2r.inputs["Shader"])
            nt.links.new(s2r.outputs["Color"], rmp.inputs["Fac"])
            lit = self._mix(nt, "MULTIPLY", rmp.outputs["Color"], colour)
        if glow_mask is not None:
            g = self._mix(nt, "MULTIPLY", colour, lin(glow[0]))
            g = self._mix(nt, "MULTIPLY", g, (glow[1], glow[1], glow[1], 1))
            lit = self._mix(nt, "MIX", lit, self._mix(nt, "ADD", lit, g), glow_mask)
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(lit, em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        self._cache[key] = m
        return m

    def instance(self, ob, M, **mat):
        """A render copy of a split piece with matrix M and cel materials."""
        c = ob.copy()
        c.data = ob.data
        c.parent = None
        self.sc.collection.objects.link(c)
        c.matrix_world = M @ ob.matrix_world
        c.hide_render = False
        for i, s in enumerate(c.material_slots):
            src = ob.data.materials[i] if i < len(ob.data.materials) else None
            s.link = "OBJECT"
            s.material = self.cel(src, **mat)
        return c

    # --- capture --------------------------------------------------------------

    def px_points(self, made):
        pts = []
        for ob in made:
            mw = ob.matrix_world
            for v in ob.data.vertices:
                p = mw @ v.co
                pts.append((p.dot(self.RIGHT) * K4, -p.dot(self.UP) * K4))
        return pts

    def frame_of(self, made, pad=4, tile=True):
        pts = self.px_points(made)
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        if tile:
            xs += [-32 * SS, 32 * SS]
            ys += [-16 * SS, 16 * SS]
        x0 = int(math.floor((min(xs) - pad * SS) / SS)) * SS
        y0 = int(math.floor((min(ys) - pad * SS) / SS)) * SS
        x1 = int(math.ceil((max(xs) + pad * SS) / SS)) * SS
        y1 = int(math.ceil((max(ys) + pad * SS) / SS)) * SS
        return x0, y0, x1, y1

    def render(self, path, x0, y0, x1, y1):
        sc, cam = self.sc, self.cam
        wpx, hpx = x1 - x0, y1 - y0
        cx, cy = (x0 + x1) / 2 / K4, (y0 + y1) / 2 / K4
        cam.location = self.RIGHT * cx - self.UP * cy - self.FWD * 120.0
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = max(wpx, hpx) / K4
        cam.data.clip_start, cam.data.clip_end = 0.1, 400.0
        sc.render.resolution_x, sc.render.resolution_y = wpx, hpx
        sc.render.resolution_percentage = 100
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)

    def shot(self, made, tmp, frame):
        """Renders `made` in the given 4x pixel frame; returns the 4x RGBA array."""
        self.render(tmp, *frame)
        a = load_rgba(tmp)
        for ob in made:
            bpy.data.objects.remove(ob)
        return a


def load_rgba(path):
    img = bpy.data.images.load(path)
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1].copy()   # row 0 = top
    bpy.data.images.remove(img)
    os.remove(path)
    return a


def save_rgba(a, path):
    h, w = a.shape[:2]
    im = bpy.data.images.new(os.path.basename(path), w, h, alpha=True)
    im.pixels[:] = np.clip(a, 0, 1)[::-1].ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def downsample(a, ss=SS, thresh=0.5):
    h, w = a.shape[0] // ss, a.shape[1] // ss
    al = a[..., 3].reshape(h, ss, w, ss).mean(axis=(1, 3))
    rgb = (a[..., :3] * a[..., 3:4]).reshape(h, ss, w, ss, 3).mean(axis=(1, 3)) / np.maximum(al, 1e-4)[..., None]
    m = al >= thresh
    out = np.zeros((h, w, 4), np.float32)
    out[..., :3] = np.where(m[..., None], np.clip(rgb, 0, 1), 0)
    out[..., 3] = m.astype(np.float32)
    return out


def wick_points(ob, M, rel=0.06, clear=0.25):
    """Candle wicks / lamp tips of a split piece (in world space after M):
    small vertex-connected islands with nothing above them. Returns the top
    point of each."""
    me = ob.data
    n = len(me.vertices)
    parent = list(range(n))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for e in me.edges:
        a, b = find(e.vertices[0]), find(e.vertices[1])
        if a != b:
            parent[a] = b
    mw = M @ ob.matrix_world
    co = np.array([tuple(mw @ v.co) for v in me.vertices], np.float32)
    roots = np.array([find(i) for i in range(n)])
    size = float(np.max(co.max(axis=0) - co.min(axis=0)))
    out = []
    for r in np.unique(roots):
        p = co[roots == r]
        ext = p.max(axis=0) - p.min(axis=0)
        if max(ext[0], ext[1]) > rel * size or ext[2] > rel * 2.5 * size:
            continue
        top = p[np.argmax(p[:, 2])]
        others = co[roots != r]
        d = np.hypot(others[:, 0] - top[0], others[:, 1] - top[1])
        if np.any((d < clear * rel * size * 4) & (others[:, 2] > top[2] + 1e-3)):
            continue
        out.append(Vector(tuple(top)))
    return out


def ink_outline(a, ink=(0.10, 0.08, 0.12), levels=10.0):
    """Icon finish at final size: posterize lightly and add a 1 px ink outline
    around the silhouette (same ink as buildings and props)."""
    h, w = a.shape[:2]
    out = a.copy()
    rgb = out[..., :3]
    out[..., :3] = np.floor(rgb * levels + 0.5) / levels
    m = a[..., 3] > 0.5
    pad = np.pad(m, 1)
    near = pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:]
    edge = near & ~m
    out[edge, :3] = ink
    out[edge, 3] = 1.0
    return out
