extends Node2D
## Draws all flat ground tiles of the current map in a single pass. Tall tiles
## (walls, trees, buildings) are separate y-sorted nodes (see block.gd).
## Tiles with "terrain" are painted by the procedural terrain shader
## (terrain_layer.gd); tiles with "overlay" get a flat decal drawn on top of it
## (e.g. railway track over gravel).

const Iso = preload("res://scripts/world/iso.gd")
const Terrain = preload("res://scripts/world/terrain_layer.gd")

var grid: Array = []
var w := 0
var h := 0
var terrain: Node2D
var overlays: Node2D


func _ready() -> void:
	terrain = Terrain.new()
	add_child(terrain)
	overlays = Node2D.new()
	overlays.draw.connect(_draw_overlays)
	add_child(overlays)


func setup(g: Array, width: int, height: int, seed_value := 0, plan: Dictionary = {}) -> void:
	grid = g
	w = width
	h = height
	terrain.setup(grid, w, h, seed_value, plan)
	queue_redraw()
	overlays.queue_redraw()


func _draw() -> void:
	for y in h:
		for x in w:
			var tid := str(grid[y][x])
			if Terrain.tile_kind(tid) != "":
				continue   # painted by the terrain shader
			var def: Dictionary = DB.tile(tid)
			var center := Iso.to_screen(Vector2(x, y))
			var tex := Assets.texture(DB.tile_texture(tid, Vector2i(x, y)))
			if tex != null and not def.has("height"):
				draw_texture(tex, center - Vector2(tex.get_width() * 0.5, tex.get_height() - Iso.TILE_H * 0.5))
				_wall_ao(x, y, center)
				continue
			var c := Color(str(def.get("color", "#ff00ff")))
			var n := float(((x * 73856093) ^ (y * 19349663)) & 255) / 255.0
			c = c.lightened((n - 0.5) * 0.08) if n > 0.5 else c.darkened((0.5 - n) * 0.08)
			var poly := Iso.diamond(center)
			draw_colored_polygon(poly, c)
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, c.darkened(0.12), 1.0)
			if not def.has("overlay"):
				_draw_detail(self, str(def.get("shape", "flat")), center, c, x, y)


## Soft shadow on floor tiles where they meet a wall behind them (x-1 / y-1),
## in two dithered bands so it stays pixel-art.
func _wall_ao(x: int, y: int, center: Vector2) -> void:
	var hw := Iso.TILE_W * 0.5
	var hh := Iso.TILE_H * 0.5
	var top := center + Vector2(0, -hh)
	var left := center + Vector2(-hw, 0)
	var right := center + Vector2(hw, 0)
	for side in [[Vector2i(x - 1, y), left], [Vector2i(x, y - 1), right]]:
		var n: Vector2i = side[0]
		if n.x < 0 or n.y < 0 or not DB.tile(str(grid[n.y][n.x])).has("height"):
			continue
		var corner: Vector2 = side[1]
		for band in [[0.42, 0.13], [0.2, 0.17]]:
			var k: float = band[0]
			draw_colored_polygon(PackedVector2Array([corner, top, top.lerp(center, k), corner.lerp(center, k)]), Color(0.05, 0.03, 0.08, band[1]))


## Overlay art runs along the tile X axis (down-right on screen). Runs along the
## Y axis are drawn mirrored. Missing art falls back to the tile's "shape" detail.
func _draw_overlays() -> void:
	for y in h:
		for x in w:
			var tid := str(grid[y][x])
			var def: Dictionary = DB.tile(tid)
			if not def.has("overlay"):
				continue
			var along_x := _same(x - 1, y, tid) or _same(x + 1, y, tid)
			var along_y := _same(x, y - 1, tid) or _same(x, y + 1, tid)
			var flip := -1.0 if along_y and not along_x else 1.0
			overlays.draw_set_transform(Iso.to_screen(Vector2(x, y)), 0.0, Vector2(flip, 1.0))
			var tex := Assets.texture(str(def["overlay"]))
			if tex != null:
				overlays.draw_texture(tex, -Vector2(tex.get_width() * 0.5, tex.get_height() - Iso.TILE_H * 0.5))
			else:
				_draw_detail(overlays, str(def.get("shape", "flat")), Vector2.ZERO, Color(str(def.get("color", "#888888"))), x, y)
	overlays.draw_set_transform(Vector2.ZERO)


func _same(x: int, y: int, tid: String) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h and str(grid[y][x]) == tid


func _draw_detail(ci: CanvasItem, shape: String, center: Vector2, c: Color, x: int, y: int) -> void:
	match shape:
		"flowers":
			var cols := [Color("#f5d76e"), Color("#f19bb5"), Color("#ffffff"), Color("#b49cf0")]
			for i in 3:
				var off := Vector2(((x * 7 + i * 13) % 30) - 15, ((y * 5 + i * 11) % 14) - 7)
				ci.draw_circle(center + off, 2.2, cols[(x + y + i) % cols.size()])
		"rail":
			# Placeholder track along the tile X axis.
			var dir := Vector2(Iso.TILE_W * 0.5, Iso.TILE_H * 0.5) * 0.5
			for i in 4:
				var tc := center + dir * (float(i) / 2.0 - 0.75)
				ci.draw_line(tc + Vector2(-6, 4), tc + Vector2(6, -4), Color("#5a4332"), 3.0)
			for o in [-5.0, 5.0]:
				var shift := Vector2(0, o)
				ci.draw_line(center - dir + shift, center + dir + shift, Color("#3a3a3a"), 2.0)
		"water":
			ci.draw_arc(center + Vector2(-6, 0), 5, PI * 1.1, PI * 1.9, 6, c.lightened(0.35), 1.5)
			ci.draw_arc(center + Vector2(8, 4), 4, PI * 1.1, PI * 1.9, 6, c.lightened(0.35), 1.5)
		"bog":
			ci.draw_circle(center + Vector2(-8, 2), 3.0, c.lightened(0.25))
			ci.draw_circle(center + Vector2(7, -3), 2.0, c.lightened(0.3))
		"checker":
			ci.draw_colored_polygon(Iso.diamond(center, 0.0, 0.5), c.lightened(0.15))
		"cracks":
			ci.draw_line(center + Vector2(-10, -2), center + Vector2(2, 3), c.darkened(0.35), 1.0)
			ci.draw_line(center + Vector2(2, 3), center + Vector2(9, -1), c.darkened(0.35), 1.0)
