"""Splits the merged meshes of IsometricSetup.blend (InteriorDecoration,
PotionsAndStuf, Weapons: one big mesh each, imported from OBJ with every
polygon strip a loose island) into one object per prop.

Islands (vertex-connected parts) are grouped when their bounding boxes touch
within `margin`; groups are sorted deterministically (rows from the back of
the sheet to the front, then left to right) and named <prefix><index>, so the
same blend always gives the same ids. Used by build_icons.py and
build_interior_pack.py.
"""
import bpy, bmesh
from mathutils import Vector


def _islands(bm):
    parent = list(range(len(bm.verts)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for e in bm.edges:
        a, b = find(e.verts[0].index), find(e.verts[1].index)
        if a != b:
            parent[a] = b
    return [find(v.index) for v in bm.verts]


def split(obj_name, prefix, margin=0.05, min_verts=12):
    """Returns [(name, object)] of the separated props (unlinked from scenes'
    render: hide_render=True). The source object is left unchanged."""
    src = bpy.data.objects[obj_name]
    bm = bmesh.new()
    bm.from_mesh(src.data)
    bm.transform(src.matrix_world)
    bm.verts.ensure_lookup_table()
    root = _islands(bm)
    isl = {}
    for v in bm.verts:
        b = isl.setdefault(root[v.index], [Vector((1e9,) * 3), Vector((-1e9,) * 3), 0])
        for k in range(3):
            b[0][k] = min(b[0][k], v.co[k])
            b[1][k] = max(b[1][k], v.co[k])
        b[2] += 1
    keys = list(isl)
    idx = {k: i for i, k in enumerate(keys)}
    par = list(range(len(keys)))

    def find(a):
        while par[a] != a:
            par[a] = par[par[a]]
            a = par[a]
        return a

    order = sorted(range(len(keys)), key=lambda i: isl[keys[i]][0].x)
    active = []
    for i in order:
        a = isl[keys[i]]
        active = [j for j in active if isl[keys[j]][1].x + margin >= a[0].x]
        for j in active:
            b = isl[keys[j]]
            if all(a[0][k] <= b[1][k] + margin and b[0][k] <= a[1][k] + margin for k in (1, 2)):
                ri, rj = find(i), find(j)
                if ri != rj:
                    par[ri] = rj
        active.append(i)
    group_of_root = {k: find(idx[k]) for k in keys}
    groups = {}
    for k in keys:
        g = groups.setdefault(group_of_root[k], [Vector((1e9,) * 3), Vector((-1e9,) * 3), 0])
        a = isl[k]
        for c in range(3):
            g[0][c] = min(g[0][c], a[0][c])
            g[1][c] = max(g[1][c], a[1][c])
        g[2] += a[2]
    kept = [g for g in groups if groups[g][2] >= min_verts]
    # Rows of the layout: back (high y) first, then left to right.
    kept.sort(key=lambda g: (-round(groups[g][1].y, 1), round(groups[g][0].x, 1)))
    rank = {g: i for i, g in enumerate(kept)}

    face_group = {}
    for f in bm.faces:
        g = group_of_root[root[f.verts[0].index]]
        if g in rank:
            face_group.setdefault(rank[g], []).append(f.index)
    out = []
    bm.faces.ensure_lookup_table()
    for gi in range(len(kept)):
        nb = bm.copy()
        nb.faces.ensure_lookup_table()
        keep = set(face_group.get(gi, []))
        bmesh.ops.delete(nb, geom=[f for f in nb.faces if f.index not in keep], context="FACES")
        loose = [v for v in nb.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(nb, geom=loose, context="VERTS")
        name = f"{prefix}{gi:03d}"
        me = bpy.data.meshes.new(name)
        nb.to_mesh(me)
        nb.free()
        for m in src.data.materials:
            me.materials.append(m)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.hide_render = True
        out.append((name, ob))
    bm.free()
    return out


def bounds(objs):
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))
