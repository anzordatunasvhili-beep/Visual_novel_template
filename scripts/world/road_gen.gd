extends RefCounted
## Algorithmic roads. A map can list "roads" whose waypoints are joined by
## meandering paths: A* over the tile grid with a noise cost field, so roads
## bend around obstacles and wander through open ground instead of running in
## straight lines. Roads prefer to reuse existing road tiles, so branches merge
## naturally. The result is deterministic for a given map and seed.
##
## Road entry: {"tile": "path", "points": [[x, y] | "object_id", ...],
##   "wander": 0.0-1.0, "widen": 0.0-1.0, "over": [tile ids], "if": condition}
## Tiles not in "over" are never overwritten. Walkable flat tiles are crossed
## (like a bog or a bridge) and everything else is avoided. By default "over"
## is every flat tile whose terrain kind is grass.

const NEIGHBORS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


static func default_over() -> Array:
	var out: Array = []
	var kinds: Dictionary = DB.terrain.get("kinds", {})
	for tid in DB.tiles:
		var t: Dictionary = DB.tiles[tid]
		if t.has("height") or not t.get("walkable", true):
			continue
		var kind := str(t.get("terrain", ""))
		if kinds.has(kind) and str(kinds[kind].get("type", "grass")) == "grass":
			out.append(tid)
	return out


static func resolve_point(p, objects: Array) -> Vector2i:
	if p is Array and (p as Array).size() >= 2:
		return Vector2i(int(p[0]), int(p[1]))
	for o in objects:
		if str(o.get("id", "")) == str(p):
			return Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
	push_warning("RoadGen: unknown road point %s" % str(p))
	return Vector2i(-1, -1)


## Carves every road whose "if" holds into grid (an Array of row Arrays of tile ids).
static func carve(grid: Array, roads: Array, seed_value: int, objects: Array = []) -> void:
	var h := grid.size()
	if h == 0:
		return
	var w := (grid[0] as Array).size()
	var fallback_over := default_over()
	for ri in roads.size():
		var road: Dictionary = roads[ri]
		if road.has("if") and not Rules.check(road["if"]):
			continue
		var tile := str(road.get("tile", "path"))
		var over: Array = road.get("over", fallback_over)
		var wander := clampf(float(road.get("wander", 0.5)), 0.0, 1.0)
		var widen := clampf(float(road.get("widen", 0.15)), 0.0, 1.0)

		var noise := FastNoiseLite.new()
		noise.seed = seed_value + ri * 7919
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.16
		var widen_noise := FastNoiseLite.new()
		widen_noise.seed = seed_value + ri * 7919 + 1
		widen_noise.frequency = 0.22

		var astar := AStarGrid2D.new()
		astar.region = Rect2i(0, 0, w, h)
		astar.cell_size = Vector2(1, 1)
		astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		astar.update()
		for y in h:
			for x in w:
				var tid := str(grid[y][x])
				var c := Vector2i(x, y)
				var n := (noise.get_noise_2d(x, y) + 1.0) * 0.5
				if tid == tile:
					astar.set_point_weight_scale(c, 0.4)
				elif tid in over:
					astar.set_point_weight_scale(c, 1.0 + wander * 6.0 * n * n)
				else:
					var def: Dictionary = DB.tile(tid)
					if def.get("walkable", true) and not def.has("height"):
						astar.set_point_weight_scale(c, 3.0)
					else:
						astar.set_point_solid(c, true)

		var pts: Array = []
		for p in road.get("points", []):
			var v := resolve_point(p, objects)
			if astar.is_in_boundsv(v):
				pts.append(v)
		for i in range(1, pts.size()):
			var a: Vector2i = pts[i - 1]
			var b: Vector2i = pts[i]
			var was_a := astar.is_point_solid(a)
			var was_b := astar.is_point_solid(b)
			astar.set_point_solid(a, false)
			astar.set_point_solid(b, false)
			var path := astar.get_id_path(a, b)
			astar.set_point_solid(a, was_a)
			astar.set_point_solid(b, was_b)
			if path.is_empty():
				push_warning("RoadGen: no route from %s to %s" % [a, b])
				continue
			for j in path.size():
				var c: Vector2i = path[j]
				_paint(grid, astar, c, tile, over)
				# Occasional widening sideways, perpendicular to the direction of travel.
				if widen > 0.0 and (widen_noise.get_noise_2d(c.x, c.y) + 1.0) * 0.5 > 1.0 - widen:
					var nxt: Vector2i = path[mini(j + 1, path.size() - 1)]
					var prv: Vector2i = path[maxi(j - 1, 0)]
					var dir := nxt - prv
					var side := Vector2i(dir.y, -dir.x).sign() if dir != Vector2i.ZERO else Vector2i(0, 1)
					if side == Vector2i.ZERO:
						side = Vector2i(0, 1)
					_paint(grid, astar, c + side, tile, over)


static func _paint(grid: Array, astar: AStarGrid2D, c: Vector2i, tile: String, over: Array) -> void:
	if not astar.is_in_boundsv(c):
		return
	if str(grid[c.y][c.x]) in over:
		grid[c.y][c.x] = tile
		astar.set_point_weight_scale(c, 0.4)
