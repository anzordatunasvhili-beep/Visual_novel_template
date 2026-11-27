extends Node2D
## A tall tile (wall, building, tree, fence). Lives in the y-sorted layer so
## it correctly hides characters standing behind it.

const Iso = preload("res://scripts/world/iso.gd")

var def: Dictionary = {}
var tile := Vector2i.ZERO
var tile_id := ""


func _draw() -> void:
	var tex := Assets.texture(DB.tile_texture(tile_id, tile) if tile_id != "" else str(def.get("texture", "")))
	if tex != null:
		draw_texture(tex, Vector2(-tex.get_width() * 0.5, Iso.TILE_H * 0.5 - tex.get_height()))
		return
	var c := Color(str(def.get("color", "#888888")))
	var hgt := float(def.get("height", 24))
	match str(def.get("shape", "block")):
		"tree", "dead_tree", "fruit_tree":
			_draw_tree(c, hgt, str(def.get("shape")))
		_:
			_draw_prism(c, hgt)


func _draw_prism(c: Color, hgt: float) -> void:
	var hw := Iso.TILE_W * 0.5
	var hh := Iso.TILE_H * 0.5
	var left := PackedVector2Array([Vector2(-hw, 0), Vector2(0, hh), Vector2(0, hh - hgt), Vector2(-hw, -hgt)])
	var right := PackedVector2Array([Vector2(0, hh), Vector2(hw, 0), Vector2(hw, -hgt), Vector2(0, hh - hgt)])
	draw_colored_polygon(left, c.darkened(0.3))
	draw_colored_polygon(right, c.darkened(0.15))
	var top := Iso.diamond(Vector2.ZERO, hgt)
	draw_colored_polygon(top, c.lightened(0.05))
	var outline := top.duplicate()
	outline.append(top[0])
	draw_polyline(outline, c.darkened(0.4), 1.0)
	if def.get("windows", false) and hgt > 30:
		draw_rect(Rect2(-hw * 0.6, -hgt * 0.55, 8, 9), Color("#f6e7a8", 0.8))
		draw_rect(Rect2(hw * 0.35, -hgt * 0.55, 8, 9), Color("#f6e7a8", 0.8))


func _draw_tree(c: Color, hgt: float, shape: String) -> void:
	draw_colored_polygon(Iso.diamond(Vector2.ZERO, 0.0, 0.5), Color(0, 0, 0, 0.22))
	var trunk := Color("#5b4030") if shape != "dead_tree" else Color("#3b3040")
	draw_rect(Rect2(-3, -hgt * 0.45, 6, hgt * 0.45 + 4), trunk)
	if shape == "dead_tree":
		draw_line(Vector2(0, -hgt * 0.4), Vector2(-12, -hgt * 0.8), trunk, 3.0)
		draw_line(Vector2(0, -hgt * 0.5), Vector2(10, -hgt * 0.9), trunk, 3.0)
		draw_line(Vector2(0, -hgt * 0.45), Vector2(0, -hgt), trunk, 3.0)
		return
	draw_circle(Vector2(0, -hgt * 0.65), hgt * 0.32, c.darkened(0.15))
	draw_circle(Vector2(-6, -hgt * 0.75), hgt * 0.24, c)
	draw_circle(Vector2(6, -hgt * 0.8), hgt * 0.2, c.lightened(0.12))
	if shape == "fruit_tree":
		for p in [Vector2(-8, -hgt * 0.6), Vector2(7, -hgt * 0.7), Vector2(0, -hgt * 0.85)]:
			draw_circle(p, 3.0, Color("#e2533d"))
