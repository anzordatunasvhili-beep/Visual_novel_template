extends Node2D
## An interactive object placed on a map (door, shop counter, job board, bed,
## pickup, barrier, corruption source, sign, dance floor, train ...).
## Behaviour is decided by its data "type"; visuals fall back to simple shapes.

const Iso = preload("res://scripts/world/iso.gd")

var data: Dictionary = {}
var tile := Vector2i.ZERO
var active := true
var hp := 0.0
var highlighted := false
var _t := 0.0


func obj_type() -> String:
	return str(data.get("type", ""))


func is_solid() -> bool:
	if data.has("solid"):
		return bool(data["solid"])
	return obj_type() in ["barrier", "source", "shop", "job", "bed", "train", "inspect", "wardrobe", "sign", "decor"]


## Decor (furniture placed for looks) can't be hovered or used.
func interactive() -> bool:
	return obj_type() != "decor"


func label() -> String:
	return str(data.get("label", obj_type().capitalize()))


func _process(delta: float) -> void:
	if obj_type() in ["barrier", "source", "pickup", "inspect"]:
		_t += delta
		queue_redraw()


var hide_art := false   # e.g. a door that is part of a pre-rendered building
var _furn_mat: ShaderMaterial

const PROP_SHADER = preload("res://shaders/prop.gdshader")
const DOOR_ALPHA := 0.5          # doors are half see-through until hovered


## Pre-rendered furniture from data/interiors.json: "furniture": id, "rot": n.
func furniture_entry() -> Dictionary:
	var fid := str(data.get("furniture", ""))
	if fid == "":
		return {}
	var list = DB.interiors.get("furniture", {}).get(fid, [])
	if typeof(list) != TYPE_ARRAY or list.is_empty():
		return {}
	return list[posmod(int(data.get("rot", 0)), list.size())]


func _ready() -> void:
	var fe := furniture_entry()
	if fe.is_empty():
		return
	_furn_mat = ShaderMaterial.new()
	_furn_mat.shader = PROP_SHADER
	_furn_mat.set_shader_parameter("grass_on", 0.0)
	_furn_mat.set_shader_parameter("sway_amp", 0.0)
	_furn_mat.set_shader_parameter("seed", float(absi(hash(str(data.get("id", "")))) % 97))
	material = _furn_mat
	_apply_hover()
	if obj_type() != "door":
		# Soft contact shadow on the floor, behind the sprite and outside its shader.
		var sh := Node2D.new()
		sh.show_behind_parent = true
		sh.draw.connect(func():
			sh.draw_colored_polygon(Iso.diamond(Vector2(2, 1), 0.0, 0.62), Color(0.04, 0.02, 0.08, 0.16))
			sh.draw_colored_polygon(Iso.diamond(Vector2(1, 0), 0.0, 0.42), Color(0.04, 0.02, 0.08, 0.14))
		)
		add_child(sh)


func _apply_hover() -> void:
	if _furn_mat == null:
		return
	_furn_mat.set_shader_parameter("hover", 1.0 if highlighted and interactive() else 0.0)
	_furn_mat.set_shader_parameter("alpha", (1.0 if highlighted else DOOR_ALPHA) if obj_type() == "door" else 1.0)


func _draw() -> void:
	if hide_art:
		return
	var fe := furniture_entry()
	if not fe.is_empty():
		var ftex := Assets.texture(str(fe.get("sprite", "")))
		if ftex != null:
			_apply_hover()
			var an: Array = fe.get("anchor", [ftex.get_width() * 0.5, ftex.get_height() - Iso.TILE_H * 0.5])
			draw_texture(ftex, -Vector2(float(an[0]), float(an[1])))
			return
	var tex := Assets.texture(str(data.get("asset", "")))
	if tex != null:
		if data.has("asset_anchor"):
			# The anchor pixel of the image sits on the tile centre.
			# "asset_flip" mirrors the image around that anchor.
			var an: Array = data["asset_anchor"]
			var flip := bool(data.get("asset_flip", false))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
			draw_texture(tex, -Vector2(float(an[0]), float(an[1])))
			draw_set_transform(Vector2.ZERO)
		else:
			draw_texture(tex, Vector2(-tex.get_width() * 0.5, Iso.TILE_H * 0.5 - tex.get_height()))
		return
	var c := Color(str(data.get("color", _default_color())))
	if highlighted and obj_type() != "door":
		var ring := Iso.diamond(Vector2.ZERO)
		ring.append(ring[0])
		draw_polyline(ring, Color(1, 0.95, 0.6), 2.0)
	match obj_type():
		"door":
			# No sprite: a half see-through door panel that firms up on hover.
			var a := 0.9 if highlighted else 0.45
			var panel := PackedVector2Array([Vector2(-10, 2), Vector2(10, -8), Vector2(10, -46), Vector2(-10, -36)])
			draw_colored_polygon(panel, Color(c.lightened(0.25), a))
			var edge := panel.duplicate()
			edge.append(panel[0])
			draw_polyline(edge, Color(1, 0.9, 0.6, a) if highlighted else Color(c.lightened(0.5), a), 1.5)
		"decor":
			_prism(c, 14.0, 0.6)
		"exit":
			draw_colored_polygon(PackedVector2Array([Vector2(-10, -4), Vector2(6, -4), Vector2(6, -10), Vector2(16, 0), Vector2(6, 10), Vector2(6, 4), Vector2(-10, 4)]), c)
		"pickup":
			var s := 6.0 + sin(_t * 4.0) * 1.5
			draw_colored_polygon(PackedVector2Array([Vector2(0, -12 - s), Vector2(s * 0.5, -12), Vector2(0, -12 + s), Vector2(-s * 0.5, -12)]), c)
			draw_colored_polygon(PackedVector2Array([Vector2(-s, -12), Vector2(0, -12 - s * 0.4), Vector2(s, -12), Vector2(0, -12 + s * 0.4)]), c.lightened(0.3))
		"barrier":
			var a := 0.45 + sin(_t * 2.0) * 0.15
			var hgt := 60.0
			var hw := Iso.TILE_W * 0.5
			draw_colored_polygon(PackedVector2Array([Vector2(-hw, 0), Vector2(hw, 0), Vector2(hw, -hgt), Vector2(-hw, -hgt)]), Color(c, a))
			for i in 4:
				var yy := -fmod(_t * 20.0 + i * 15.0, hgt)
				draw_line(Vector2(-hw + 4, yy), Vector2(hw - 4, yy), Color(1, 1, 1, 0.25), 1.0)
		"source":
			var pulse := 1.0 + sin(_t * 3.0) * 0.08
			draw_colored_polygon(PackedVector2Array([Vector2(0, -70 * pulse), Vector2(16, -30), Vector2(10, 0), Vector2(-10, 0), Vector2(-16, -30)]), c)
			draw_arc(Vector2(0, -35), 28 * pulse, 0, TAU, 24, Color(c.lightened(0.4), 0.5), 2.0)
		"dance_floor":
			draw_colored_polygon(Iso.diamond(Vector2.ZERO, 0.0, 0.9), Color(c, 0.75))
			draw_colored_polygon(Iso.diamond(Vector2.ZERO, 0.0, 0.45), c.lightened(0.3))
		"bed":
			_prism(c, 12.0, 0.8)
			draw_rect(Rect2(-14, -20, 12, 6), Color("#f2efe6"))
		"train":
			_prism(c, 34.0, 1.0)
			draw_rect(Rect2(-14, -42, 10, 8), Color("#f6e7a8"))
			draw_rect(Rect2(4, -42, 10, 8), Color("#f6e7a8"))
		"sign":
			draw_line(Vector2(0, 0), Vector2(0, -22), Color("#5b4030"), 3.0)
			draw_rect(Rect2(-12, -32, 24, 12), c)
		"inspect":
			var glow := 0.5 + sin(_t * 2.0) * 0.2
			_prism(c, 40.0, 0.5)
			draw_circle(Vector2(0, -46), 7, Color(c.lightened(0.5), glow))
		_:
			_prism(c, 16.0, 0.75)
			var glyph := str(data.get("glyph", _default_glyph()))
			draw_string(ThemeDB.fallback_font, Vector2(-10, -22), glyph, HORIZONTAL_ALIGNMENT_CENTER, 20, 14, Color.WHITE)


func _prism(c: Color, hgt: float, s: float) -> void:
	var hw := Iso.TILE_W * 0.5 * s
	var hh := Iso.TILE_H * 0.5 * s
	draw_colored_polygon(PackedVector2Array([Vector2(-hw, 0), Vector2(0, hh), Vector2(0, hh - hgt), Vector2(-hw, -hgt)]), c.darkened(0.3))
	draw_colored_polygon(PackedVector2Array([Vector2(0, hh), Vector2(hw, 0), Vector2(hw, -hgt), Vector2(0, hh - hgt)]), c.darkened(0.15))
	draw_colored_polygon(Iso.diamond(Vector2.ZERO, hgt, s), c)


func _default_color() -> String:
	match obj_type():
		"door": return "#4a3022"
		"exit": return "#f0d878"
		"shop": return "#c08a3e"
		"job": return "#6b8e5a"
		"pickup": return "#9ee6ff"
		"barrier": return "#a77bff"
		"source": return "#3d2347"
		"dance_floor": return "#c9a24a"
		"bed": return "#7a5a8c"
		"train": return "#3b4a5a"
		"wardrobe": return "#8c5a3c"
		"sign": return "#9b7a52"
		"inspect": return "#6d7fb0"
	return "#888888"


func _default_glyph() -> String:
	match obj_type():
		"shop": return "$"
		"job": return "!"
		"wardrobe": return "W"
	return "?"
