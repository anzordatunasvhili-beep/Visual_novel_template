extends RefCounted
## Placement of trees and street lamps (data/vegetation.json, data/props.json).
##
## * Every tile whose tiles.json entry has "prop" (tree, fruit_tree, dead_tree)
##   gets a tree: species/rotation, mirroring, size, a small offset and the
##   canopy colour are seeded by the tile, and neighbours never repeat species.
## * Extra trees are scattered in open meadows (all 8 neighbours open grass),
##   so they never block a path.
## * Lamps stand next to roads with the lantern hanging over the road, spaced out.
## Deterministic for a map + seed.

const NEIGH8 := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]


static func rnd(x: int, y: int, salt: int) -> float:
	return float(hash(Vector3i(x, y, salt)) & 0xFFFFFF) / 16777216.0


static func weighted(list: Array, r: float) -> String:
	var total := 0.0
	for e in list:
		total += float(e[1])
	var acc := r * total
	for e in list:
		acc -= float(e[1])
		if acc <= 0.0:
			return str(e[0])
	return str(list[-1][0]) if not list.is_empty() else "#5f9e45"


## blocked: tiles that must stay free (building footprints, doors, objects...).
static func plan(grid: Array, seed_value: int, blocked: Dictionary) -> Dictionary:
	var veg: Dictionary = DB.vegetation
	var live: Array = DB.props.get("trees", [])
	var dead: Array = DB.props.get("dead_trees", [])
	var out := {"trees": [], "lamps": [], "solid": []}
	if live.is_empty():
		return out
	var h := grid.size()
	var w := (grid[0] as Array).size() if h > 0 else 0
	var chosen := {}       # tile -> variant index (no repeats next to each other)
	var jit := float(veg.get("jitter", 0.22))
	var srange: Array = veg.get("scale", [0.85, 1.1])
	var canopy: Dictionary = veg.get("canopy", {})

	var add_tree := func(t: Vector2i, kind: String) -> void:
		var pool: Array = dead if kind == "dead_tree" and not dead.is_empty() else live
		var idx := int(rnd(t.x, t.y, seed_value) * pool.size()) % pool.size()
		var guard := 0
		while guard < pool.size() and (chosen.get(t + Vector2i(-1, 0), -1) == idx or chosen.get(t + Vector2i(0, -1), -1) == idx
				or chosen.get(t + Vector2i(-1, -1), -1) == idx or chosen.get(t + Vector2i(1, -1), -1) == idx):
			idx = (idx + 1 + int(rnd(t.x, t.y, seed_value + 9 + guard) * 3.0)) % pool.size()
			guard += 1
		chosen[t] = idx
		var fruit := kind == "fruit_tree"
		var pal: Array = canopy.get("fruit" if fruit else "default", [["#5f9e45", 1]])
		out["trees"].append({
			"tile": t, "kind": kind, "variant": pool[idx],
			"offset": Vector2(rnd(t.x, t.y, seed_value + 2) - 0.5, rnd(t.x, t.y, seed_value + 3) - 0.5) * 2.0 * jit,
			"scale": lerpf(float(srange[0]), float(srange[1]), rnd(t.x, t.y, seed_value + 4)),
			"flip": rnd(t.x, t.y, seed_value + 5) < 0.5,
			"canopy": Color(weighted(pal, rnd(t.x, t.y, seed_value + 6))),
			"fruit": fruit, "seed": rnd(t.x, t.y, seed_value + 7),
		})

	for y in h:
		for x in w:
			var kind := str(DB.tile(str(grid[y][x])).get("prop", ""))
			if kind != "":
				add_tree.call(Vector2i(x, y), kind)

	# Scatter in open meadows.
	var sc: Dictionary = veg.get("scatter", {})
	var open_tiles: Array = sc.get("tiles", ["grass", "flowers"])
	var density := float(sc.get("density", 0.05))
	var is_open := func(t: Vector2i) -> bool:
		return t.x >= 0 and t.y >= 0 and t.x < w and t.y < h and str(grid[t.y][t.x]) in open_tiles and not blocked.has(t) and not chosen.has(t)
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var t := Vector2i(x, y)
			if rnd(x, y, seed_value + 11) >= density or not is_open.call(t):
				continue
			var ok := true
			for d in NEIGH8:
				if not is_open.call(t + d):
					ok = false
					break
			if ok:
				add_tree.call(t, "tree")
				out["solid"].append(t)

	# Street lamps beside the road, lantern over it.
	var lcfg: Dictionary = veg.get("lamps", {})
	var lamps: Array = DB.props.get("lamps", [])
	var roads: Array = lcfg.get("road_tiles", ["path"])
	var by_facing := {}
	for l in lamps:
		by_facing[str(l["facing"])] = l
	var cands: Array = []
	for y in h:
		for x in w:
			var t := Vector2i(x, y)
			if not is_open.call(t) and not (str(grid[y][x]) in ["sand"] and not blocked.has(t) and not chosen.has(t)):
				continue
			if x + 1 < w and str(grid[y][x + 1]) in roads and by_facing.has("x"):
				cands.append([rnd(x, y, seed_value + 21), t, "x"])
			elif y + 1 < h and str(grid[y + 1][x]) in roads and by_facing.has("y"):
				cands.append([rnd(x, y, seed_value + 21), t, "y"])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var spacing := int(lcfg.get("spacing", 6))
	var placed: Array = []
	for c in cands:
		if placed.size() >= int(lcfg.get("max", 24)):
			break
		var t: Vector2i = c[1]
		var near := false
		for p: Vector2i in placed:
			if maxi(absi(p.x - t.x), absi(p.y - t.y)) < spacing:
				near = true
				break
		if near:
			continue
		placed.append(t)
		var v: Dictionary = by_facing[str(c[2])]
		var lo: Array = v.get("light_offset", [0.0, 0.0])
		out["lamps"].append({"tile": t, "variant": v, "light": Vector2(t) + Vector2(float(lo[0]), float(lo[1]))})
		out["solid"].append(t)
	return out
