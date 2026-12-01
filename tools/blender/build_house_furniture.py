"""Procedural home furniture (stairs, bathtub, sofa, bookshelf, kitchen counter,
fireplace, plants, ...) rendered with the same camera, scale and cel look as
the other interior sprites. Any .blend with the game's isometric camera works
(IsometricSetup.blend):

    blender -b --disable-autoexec <abs>/IsometricSetup.blend --python tools/blender/build_house_furniture.py -- <project_dir>

Pieces are built from boxes, cylinders and spheres in game units (one tile =
2 x 2 units, the tile centre at the origin). Pieces with a front are built
facing -Y; rotation 90 turns them to face the other wall.
Writes assets/interior/house_*.png and data/house_furniture.json, which DB
merges into the furniture catalogue.
"""
import bpy, bmesh, sys, os, json, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mathutils import Vector, Matrix
import iso_render as ir

PROJECT = sys.argv[sys.argv.index("--") + 1]
ONLY = sys.argv[sys.argv.index("--") + 2:]
OUT = os.path.join(PROJECT, "assets", "interior")
os.makedirs(OUT, exist_ok=True)
SS = ir.SS
st = ir.Stage()

WOOD = "#b9824f"
WOOD_DARK = "#7a4e30"
WOOD_LIGHT = "#d9b07a"
CREAM = "#efe3c8"
WHITE = "#f4f1ea"
STONE = "#b3aca4"
STONE_DARK = "#7d7570"
BRASS = "#d8a84a"
IRON = "#4a4550"
FLAME = "#ffc870"


class Piece:
    def __init__(self):
        self.objs = []       # (bmesh, colour)
        self.lights = []     # (world point, kind, colour, radius)

    def _add(self, bm, col, M=None):
        if M is not None:
            bmesh.ops.transform(bm, matrix=M, verts=bm.verts)
        self.objs.append((bm, col))

    def box(self, x0, y0, z0, x1, y1, z1, col):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        M = Matrix.Translation(Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))) @ \
            Matrix.Diagonal(Vector((abs(x1 - x0), abs(y1 - y0), abs(z1 - z0), 1)))
        self._add(bm, col, M)

    def cyl(self, cx, cy, z0, z1, r, col, seg=14, r2=None):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=r if r2 is None else r2, depth=z1 - z0)
        self._add(bm, col, Matrix.Translation(Vector((cx, cy, (z0 + z1) / 2))))

    def ball(self, cx, cy, cz, r, col, sz=1.0):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=7, radius=r)
        self._add(bm, col, Matrix.Translation(Vector((cx, cy, cz))) @ Matrix.Diagonal(Vector((1, 1, sz, 1))))

    def block(self, c, size, rot_y, col):
        """A box centred at c, turned rot_y radians about Y (arch stones)."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        M = Matrix.Translation(Vector(c)) @ Matrix.Rotation(rot_y, 4, "Y") @ Matrix.Diagonal(Vector((size[0], size[1], size[2], 1)))
        self._add(bm, col, M)

    def light(self, x, y, z, kind="flame", col=FLAME, r=9):
        self.lights.append((Vector((x, y, z)), kind, col, r))


# --- pieces ------------------------------------------------------------------------

def stairs_up(p):
    """Solid wooden staircase rising toward +Y (the back wall), banister on the right."""
    n, top = 7, 2.7
    y0, y1 = -0.95, 0.95
    d = (y1 - y0) / n
    for i in range(n):
        h = top * (i + 1) / n
        p.box(-0.78, y0 + i * d, 0.0, 0.62, y1, h - 0.06, WOOD_DARK)
        p.box(-0.8, y0 + i * d - 0.03, h - 0.07, 0.64, y0 + (i + 1) * d, h, WOOD_LIGHT)
    for i in range(0, n + 1, 2):
        h = top * min(i + 1, n) / n
        y = y0 + i * d + d * 0.5
        if y > y1:
            y = y1 - 0.05
        p.box(0.66, y - 0.04, h - 0.1, 0.74, y + 0.04, h + 0.75, WOOD)
    p.box(0.64, y0 + 0.1, top / n + 0.62, 0.76, y1, top + 0.62, WOOD_DARK)   # rail (approx. slope by steps)


def stairs_down(p):
    """Top of a staircase going down: a dark opening with a few steps and a railing."""
    p.box(-0.8, -0.9, 0.0, 0.8, 0.9, 0.02, "#2a2230")
    for i in range(4):
        y = -0.9 + i * 0.36
        p.box(-0.74, y, 0.02, 0.74, y + 0.24, 0.03, ["#8a6444", "#6d4d35", "#523a29", "#3c2b22"][i])
    for x0, y0, x1, y1 in ((0.8, -0.95, 0.9, 0.95), (-0.9, 0.85, 0.9, 0.95)):
        p.box(x0, y0, 0.86, x1, y1, 0.94, WOOD_DARK)
    for y in (-0.9, -0.3, 0.3, 0.9):
        p.box(0.81, y - 0.04, 0.0, 0.89, y + 0.04, 0.9, WOOD)
    for x in (-0.9, -0.3, 0.3):
        p.box(x - 0.04, 0.86, 0.0, x + 0.04, 0.94, 0.9, WOOD)


def bathtub(p):
    """Clawfoot tub along Y with brass feet and a tap at the back end."""
    z0, z1 = 0.22, 0.95
    w, l, t = 0.62, 0.92, 0.09
    p.box(-w, -l, z0, w, l, z0 + 0.12, WHITE)
    p.box(-w, -l, z0, -w + t, l, z1, WHITE)
    p.box(w - t, -l, z0, w, l, z1, WHITE)
    p.box(-w, -l, z0, w, -l + t, z1, WHITE)
    p.box(-w, l - t, z0, w, l, z1 + 0.08, WHITE)
    p.box(-w + t, -l + t, z0, w - t, l - t, z1 - 0.18, "#8fd3e8")
    for x in (-w + 0.12, w - 0.12):
        for y in (-l + 0.14, l - 0.14):
            p.cyl(x, y, 0.0, z0, 0.07, BRASS, seg=8)
    p.cyl(0, l - 0.18, z1, z1 + 0.32, 0.04, BRASS, seg=8)
    p.box(-0.04, l - 0.42, z1 + 0.26, 0.04, l - 0.16, z1 + 0.32, BRASS)
    p.box(-w, -l, z1 - 0.02, w, -l + t, z1 + 0.02, CREAM)


def privy(p):
    """Wooden water closet: box seat with a white bowl ring and a cistern on the wall side."""
    p.box(-0.42, -0.45, 0.0, 0.42, 0.35, 0.72, WOOD)
    p.box(-0.46, -0.5, 0.72, 0.46, 0.38, 0.78, WOOD_LIGHT)
    p.cyl(0, -0.08, 0.78, 0.81, 0.27, WHITE)
    p.cyl(0, -0.08, 0.78, 0.82, 0.17, "#6a8a96")
    p.box(-0.4, 0.42, 1.5, 0.4, 0.8, 2.0, WOOD_DARK)
    p.box(-0.03, 0.55, 0.78, 0.03, 0.62, 1.5, BRASS)
    p.box(0.3, 0.38, 1.55, 0.34, 0.44, 1.85, BRASS)


def sofa(p, col="#a8455a"):
    p.box(-0.9, -0.55, 0.12, 0.9, 0.55, 0.52, col)
    p.box(-0.9, 0.3, 0.52, 0.9, 0.6, 1.15, col)
    for x0 in (-0.98, 0.78):
        p.box(x0, -0.58, 0.12, x0 + 0.2, 0.6, 0.8, col)
    for x0 in (-0.78, 0.0):
        p.box(x0, -0.5, 0.52, x0 + 0.78, 0.28, 0.66, "#c25c70" if col == "#a8455a" else col)
    for x in (-0.85, 0.85):
        for y in (-0.5, 0.5):
            p.box(x - 0.05, y - 0.05, 0.0, x + 0.05, y + 0.05, 0.12, WOOD_DARK)


def armchair(p, col="#3f6f8f"):
    p.box(-0.55, -0.55, 0.12, 0.55, 0.55, 0.52, col)
    p.box(-0.55, 0.3, 0.52, 0.55, 0.6, 1.25, col)
    for x0 in (-0.65, 0.45):
        p.box(x0, -0.58, 0.12, x0 + 0.2, 0.6, 0.82, col)
    p.box(-0.45, -0.5, 0.52, 0.45, 0.28, 0.66, "#5a8bab")
    for x in (-0.55, 0.55):
        for y in (-0.5, 0.5):
            p.box(x - 0.05, y - 0.05, 0.0, x + 0.05, y + 0.05, 0.12, WOOD_DARK)


def bookshelf(p):
    rng = random.Random(7)
    x0, x1, y0, y1, top = -0.9, 0.9, 0.35, 0.85, 2.5
    p.box(x0, y0 + 0.4, 0, x1, y1, top, WOOD_DARK)          # back
    p.box(x0, y0, 0, x0 + 0.08, y1, top, WOOD)
    p.box(x1 - 0.08, y0, 0, x1, y1, top, WOOD)
    p.box(x0, y0, top - 0.08, x1, y1, top + 0.04, WOOD)
    books = ["#a8455a", "#3f6f8f", "#5d8a4a", "#d8a84a", "#7a5a8c", "#c9764a", "#efe3c8"]
    for i, z in enumerate((0.0, 0.62, 1.24, 1.86)):
        p.box(x0, y0, z, x1, y1, z + 0.07, WOOD)
        x = x0 + 0.1
        while x < x1 - 0.22:
            bw = rng.uniform(0.07, 0.14)
            bh = rng.uniform(0.32, 0.48)
            if rng.random() < 0.12:
                x += 0.12
                continue
            p.box(x, y0 + 0.06, z + 0.07, x + bw, y1 - 0.08, z + 0.07 + bh, rng.choice(books))
            x += bw + 0.015


def counter(p):
    """Kitchen counter: cabinet with a stone top, a cutting board, a jar and a pot."""
    p.box(-0.92, -0.5, 0.0, 0.92, 0.85, 0.95, WOOD)
    p.box(-0.96, -0.56, 0.95, 0.96, 0.9, 1.05, STONE)
    for x0 in (-0.85, 0.03):
        p.box(x0, -0.52, 0.12, x0 + 0.8, -0.5, 0.85, WOOD_LIGHT)
        p.box(x0 + 0.62, -0.55, 0.45, x0 + 0.7, -0.52, 0.55, BRASS)
    p.box(-0.7, -0.3, 1.05, -0.15, 0.2, 1.09, WOOD_LIGHT)
    p.cyl(0.25, 0.4, 1.05, 1.35, 0.13, "#c9764a", seg=10)
    p.cyl(0.25, 0.4, 1.35, 1.4, 0.09, WOOD_DARK, seg=10)
    p.cyl(0.65, 0.2, 1.05, 1.25, 0.18, IRON, seg=12)
    p.ball(-0.45, -0.05, 1.14, 0.06, "#c23b3b")
    p.ball(-0.32, 0.05, 1.14, 0.06, "#e0b23a")


def fireplace(p):
    """Stone hearth against the back wall with a fire glowing inside."""
    y0, y1 = 0.1, 0.95
    p.box(-0.95, y0, 0.0, 0.95, y1, 1.5, STONE)
    p.box(-1.0, y0 - 0.08, 1.5, 1.0, y1, 1.66, WOOD_DARK)               # mantel
    p.box(-0.55, y0 - 0.01, 0.12, 0.55, y1 - 0.25, 1.05, "#2a1e1c")      # opening
    p.box(-1.0, y0 - 0.3, 0.0, 1.0, y0, 0.1, STONE_DARK)                 # hearth stone
    for x in (-0.25, 0.0, 0.25):
        p.box(x - 0.08, y0 + 0.1, 0.12, x + 0.08, y0 + 0.5, 0.22, WOOD_DARK)
    p.ball(0.0, y0 + 0.3, 0.38, 0.22, "#ff9a3a", sz=1.3)
    p.ball(0.0, y0 + 0.28, 0.42, 0.12, "#ffe08a", sz=1.4)
    p.cyl(-0.6, y0 + 0.2, 1.66, 1.9, 0.07, CREAM, seg=8)
    p.cyl(0.55, y0 + 0.2, 1.66, 1.82, 0.1, "#7a5a8c", seg=8)
    p.light(0.0, y0 + 0.25, 0.45, "glow", "#ffb060", 22)


def plant(p):
    p.cyl(0, 0, 0.0, 0.55, 0.28, "#c9764a", seg=12, r2=0.34)
    p.cyl(0, 0, 0.5, 0.58, 0.36, "#a85f3a", seg=12)
    rng = random.Random(3)
    for i in range(7):
        a = i / 7 * math.tau
        r = 0.18 if i else 0.0
        p.ball(math.cos(a) * r, math.sin(a) * r, 0.85 + rng.uniform(0, 0.4), rng.uniform(0.2, 0.28),
               rng.choice(["#4f8a45", "#5d9a4f", "#3f7539"]))


def washstand(p):
    """Washstand with a basin, a jug and a mirror on the wall side."""
    p.box(-0.6, -0.35, 0.0, 0.6, 0.6, 0.85, WOOD)
    p.box(-0.64, -0.4, 0.85, 0.64, 0.64, 0.92, STONE)
    p.cyl(-0.12, 0.08, 0.92, 1.08, 0.3, WHITE, seg=14, r2=0.34)
    p.cyl(-0.12, 0.08, 1.0, 1.09, 0.25, "#8fd3e8", seg=14)
    p.cyl(0.4, 0.3, 0.92, 1.25, 0.1, WHITE, seg=10, r2=0.07)
    p.box(-0.45, 0.62, 1.15, 0.45, 0.7, 2.2, WOOD_DARK)
    p.box(-0.37, 0.6, 1.23, 0.37, 0.63, 2.12, "#b8d8e8")


def kitchen_table(p):
    """Small square dining table set for a meal."""
    p.box(-0.75, -0.75, 0.82, 0.75, 0.75, 0.92, WOOD)
    for x in (-0.65, 0.65):
        for y in (-0.65, 0.65):
            p.box(x - 0.06, y - 0.06, 0.0, x + 0.06, y + 0.06, 0.82, WOOD_DARK)
    p.box(-0.5, -0.12, 0.92, 0.5, 0.12, 0.93, CREAM)
    for x, y in ((-0.35, -0.4), (0.35, 0.4)):
        p.cyl(x, y, 0.92, 0.95, 0.15, WHITE, seg=12)
    p.cyl(0.05, 0.0, 0.93, 1.1, 0.09, "#c9764a", seg=8)
    p.ball(0.05, 0.0, 1.2, 0.1, "#e06a8a")


def rug_round(p):
    p.cyl(0, 0, 0.0, 0.02, 0.92, "#8c3b4a", seg=24)
    p.cyl(0, 0, 0.0, 0.03, 0.7, "#c9a24a", seg=24)
    p.cyl(0, 0, 0.0, 0.04, 0.48, "#8c3b4a", seg=24)


def lamp_stand(p):
    p.cyl(0, 0, 0.0, 0.06, 0.22, IRON, seg=10)
    p.cyl(0, 0, 0.06, 1.7, 0.035, IRON, seg=6)
    p.cyl(0, 0, 1.6, 2.0, 0.26, "#f2d79a", seg=10, r2=0.16)
    p.light(0, 0, 1.78, "glow", "#ffd68a", 20)


def vanity(p):
    """Dressing table with a round mirror and perfume bottles."""
    p.box(-0.8, 0.0, 0.0, 0.8, 0.75, 0.8, "#e8d3b8")
    p.box(-0.84, -0.04, 0.8, 0.84, 0.79, 0.86, WOOD_LIGHT)
    p.box(-0.05, 0.55, 0.86, 0.05, 0.62, 1.2, WOOD_DARK)
    bm_r = 0.5
    p.cyl(0, 0.66, 1.2 + bm_r, 1.2 + bm_r + 0.0001, bm_r, WOOD_DARK)  # placeholder (removed below)
    p.objs.pop()
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=18, radius1=0.48, radius2=0.48, depth=0.06)
    p._add(bm, WOOD_DARK, Matrix.Translation(Vector((0, 0.62, 1.68))) @ Matrix.Rotation(math.radians(90), 4, "X"))
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=18, radius1=0.4, radius2=0.4, depth=0.06)
    p._add(bm, "#b8d8e8", Matrix.Translation(Vector((0, 0.58, 1.68))) @ Matrix.Rotation(math.radians(90), 4, "X"))
    for x, c in ((-0.55, "#d98bb5"), (-0.4, "#8fd3e8"), (0.5, "#d8a84a")):
        p.cyl(x, 0.3, 0.86, 1.06, 0.06, c, seg=8)
    p.box(-0.6, -0.5, 0.0, -0.2, -0.15, 0.5, "#d98bb5")


# Gateway at a map exit. Its numbers are shared with the game (scripts/world/map_object.gd
# draws the portal inside the opening): pillars at +-ARCH_X, spring ARCH_SPRING, inner
# radius ARCH_R (Blender units; one tile = 2 units). Spans X at rot 0.
ARCH_X, ARCH_SPRING, ARCH_R, PILLAR = 0.86, 2.0, 0.66, 0.4


def gate_arch(p):
    stone, stone2, moss = "#c9c0b2", "#a89e92", "#5d8a4a"
    t = 0.34                                       # depth of the arch
    for sx in (-1, 1):
        x = sx * ARCH_X
        p.box(x - 0.3, -0.3, 0.0, x + 0.3, 0.3, 0.28, stone2)                       # plinth
        for k in range(5):                                                         # coursed pillar
            z0 = 0.28 + k * (ARCH_SPRING - 0.28) / 5
            z1 = z0 + (ARCH_SPRING - 0.28) / 5 - 0.03
            inset = 0.0 if k % 2 == 0 else 0.03
            p.box(x - PILLAR / 2 + inset, -t / 2 - 0.02 + inset, z0, x + PILLAR / 2 - inset, t / 2 + 0.02 - inset, z1, stone if k % 2 == 0 else stone2)
        p.box(x - 0.26, -0.24, ARCH_SPRING - 0.06, x + 0.26, 0.24, ARCH_SPRING + 0.04, stone2)   # impost
    # voussoirs around the semicircle
    n = 9
    rc = ARCH_R + 0.17
    for i in range(n):
        a = math.pi * (i + 0.5) / n
        cx, cz = math.cos(a) * rc, ARCH_SPRING + math.sin(a) * rc
        p.block((cx, 0, cz), (0.31, t, 0.34 if i != n // 2 else 0.46), -(a - math.pi / 2), stone if i % 2 == 0 else stone2)
    # cap stones over the arch, lanterns on the pillar tops
    p.box(-ARCH_X - 0.22, -0.2, ARCH_SPRING + 0.04, -ARCH_X + 0.22, 0.2, ARCH_SPRING + 0.5, stone)
    p.box(ARCH_X - 0.22, -0.2, ARCH_SPRING + 0.04, ARCH_X + 0.22, 0.2, ARCH_SPRING + 0.5, stone)
    for sx in (-1, 1):
        x = sx * ARCH_X
        p.box(x - 0.11, -0.11, ARCH_SPRING + 0.5, x + 0.11, 0.11, ARCH_SPRING + 0.53, IRON)
        p.box(x - 0.08, -0.08, ARCH_SPRING + 0.53, x + 0.08, 0.08, ARCH_SPRING + 0.75, "#ffe7a6")
        p.box(x - 0.11, -0.11, ARCH_SPRING + 0.75, x + 0.11, 0.11, ARCH_SPRING + 0.8, IRON)
        p.light(x, 0, ARCH_SPRING + 0.64, "glow", "#ffd68a", 14)
    # ivy on the left pillar and over the arch
    rng = random.Random(11)
    for k in range(9):
        z = rng.uniform(0.3, ARCH_SPRING + 0.4)
        p.ball(-ARCH_X + rng.uniform(-0.22, 0.22), rng.choice((-1, 1)) * 0.19, z, rng.uniform(0.09, 0.15), rng.choice([moss, "#4f7a45", "#6f9a55"]))
    for k in range(5):
        a = rng.uniform(0.55, 2.6)
        p.ball(math.cos(a) * (rc + 0.12), -0.18, ARCH_SPRING + math.sin(a) * (rc + 0.12), rng.uniform(0.08, 0.13), rng.choice([moss, "#4f7a45"]))


PIECES = {
    "gate_arch": (gate_arch, [0, 90], "floor"),
    "stairs_up": (stairs_up, [0, 90], "floor"),
    "stairs_down": (stairs_down, [0, 90], "floor"),
    "bathtub": (bathtub, [0, 90], "floor"),
    "privy": (privy, [0, 90], "floor"),
    "sofa": (sofa, [0, 90], "floor"),
    "sofa_green": (lambda p: sofa(p, "#4f7a55"), [0, 90], "floor"),
    "armchair": (armchair, [0, 90], "floor"),
    "bookshelf": (bookshelf, [0, 90], "floor"),
    "counter": (counter, [0, 90], "floor"),
    "fireplace": (fireplace, [0, 90], "floor"),
    "plant": (plant, [0], "floor"),
    "washstand": (washstand, [0, 90], "floor"),
    "kitchen_table": (kitchen_table, [0], "floor"),
    "rug_round": (rug_round, [0], "flat"),
    "lamp_stand": (lamp_stand, [0], "floor"),
    "vanity": (vanity, [0, 90], "floor"),
}

jpath = os.path.join(PROJECT, "data", "house_furniture.json")
catalogue = {}
if ONLY and os.path.exists(jpath):
    catalogue = json.load(open(jpath, encoding="utf-8")).get("furniture", {})

for fid, (fn, rots, kind) in PIECES.items():
    if ONLY and fid not in ONLY:
        continue
    catalogue[fid] = []
    for ri, rot in enumerate(rots):
        p = Piece()
        fn(p)
        R = Matrix.Rotation(math.radians(rot), 4, "Z")
        made = []
        for i, (bm, col) in enumerate(p.objs):
            bmesh.ops.transform(bm, matrix=R, verts=bm.verts)
            me = bpy.data.meshes.new(f"{fid}_{i}")
            bm.to_mesh(me)
            bm.free()
            ob = bpy.data.objects.new(me.name, me)
            st.sc.collection.objects.link(ob)
            ob.data.materials.append(st.cel(None, base=col))
            made.append(ob)
        frame = st.frame_of(made)
        x0, y0, x1, y1 = frame
        lights = []
        for q, lk, col, rad in p.lights:
            q = R @ q
            px = (q.dot(st.RIGHT) * ir.K4 - x0) / SS
            py = (-q.dot(st.UP) * ir.K4 - y0) / SS
            lights.append({"p": [round(px, 1), round(py, 1)], "kind": lk, "color": col, "r": rad})
        a = st.shot(made, os.path.join(OUT, f"house_{fid}_{ri}_4x.png"), frame)
        ir.save_rgba(ir.downsample(a), os.path.join(OUT, f"house_{fid}_{ri}.png"))
        e = {"sprite": f"interior/house_{fid}_{ri}.png", "anchor": [-x0 // SS, -y0 // SS],
             "size": [(x1 - x0) // SS, (y1 - y0) // SS], "kit": "house", "rot": rot, "kind": kind}
        if lights:
            e["lights"] = lights
        catalogue[fid].append(e)
    print("house", fid, len(rots))

with open(jpath, "w", encoding="utf-8") as f:
    json.dump({"_doc": "Generated by tools/blender/build_house_furniture.py; merged into the furniture of interiors.json. "
                       "Pieces with a front face -Y at rot 0.", "furniture": catalogue}, f, indent=1)
print("wrote house_furniture.json", len(catalogue))
