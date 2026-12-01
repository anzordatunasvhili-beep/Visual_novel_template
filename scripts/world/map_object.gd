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
	if furniture_kind() in ["flat", "hang"]:
		return false      # rugs and chandeliers: walk on / under them
	return obj_type() in ["barrier", "source", "shop", "job", "bed", "train", "inspect", "wardrobe", "sign", "decor"]


## Decor (furniture placed for looks) can't be hovered or used.
## Tiles this object blocks. A barrier with "reach": [before, after] spans that
## many extra tiles along its "axis" ("y" by default: across a road running along x).
func blocked_tiles() -> Array:
	var out: Array = [tile]
	if data.has("reach"):
		var r: Array = data["reach"]
		var step := Vector2i(0, 1) if str(data.get("axis", "y")) == "y" else Vector2i(1, 0)
		for k in range(-int(r[0]), int(r[1]) + 1):
			if k != 0:
				out.append(tile + step * k)
	return out


func interactive() -> bool:
	return obj_type() != "decor" and obj_type() != "inner_door"


func label() -> String:
	return str(data.get("label", obj_type().capitalize()))


func _process(delta: float) -> void:
	if obj_type() in ["barrier", "source", "pickup", "inspect", "exit"]:
		_t += delta
		queue_redraw()
		if _portal_back != null:
			_portal_back.queue_redraw()
			_portal_front.queue_redraw()


var hide_art := false   # e.g. a door that is part of a pre-rendered building
var exit_dir := Vector2(1, 0)   # exits: the way out, in tile space
var door_open := false          # inner doors: someone is next to it
var door_locked := false        # inner doors: someone inside wants privacy
var _furn_mat: ShaderMaterial

const PROP_SHADER = preload("res://shaders/prop.gdshader")
const FLAME_SHADER = preload("res://shaders/flame.gdshader")
const DOOR_ALPHA := 0.5          # doors are half see-through until hovered
const FLAME_SIZE := Vector2(4, 7)   # art pixels of a flame core (flame.gdshader core_px)
static var _white: Texture2D


## Pre-rendered furniture from data/interiors.json: "furniture": id, "rot": n.
func furniture_entry() -> Dictionary:
	var fid := str(data.get("furniture", ""))
	if fid == "":
		return {}
	var list = DB.interiors.get("furniture", {}).get(fid, [])
	if typeof(list) != TYPE_ARRAY or list.is_empty():
		return {}
	return list[posmod(int(data.get("rot", 0)), list.size())]


## "floor" (default), "flat" (rug), "hang" (chandelier) or "wall" (on a back wall)
func furniture_kind() -> String:
	return str(furniture_entry().get("kind", "floor"))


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
	if fe.has("lights"):
		_add_lights(fe)
	if obj_type() == "exit":
		_add_portal()
	if obj_type() not in ["door", "inner_door"] and furniture_kind() == "floor":
		# Soft contact shadow on the floor, behind the sprite and outside its shader.
		var sh := Node2D.new()
		sh.show_behind_parent = true
		sh.draw.connect(func():
			sh.draw_colored_polygon(Iso.diamond(Vector2(2, 1), 0.0, 0.62), Color(0.04, 0.02, 0.08, 0.16))
			sh.draw_colored_polygon(Iso.diamond(Vector2(1, 0), 0.0, 0.42), Color(0.04, 0.02, 0.08, 0.14))
		)
		add_child(sh)


## Flames and glows of the piece (sprite pixels in its "lights"), additive on top.
func _add_lights(fe: Dictionary) -> void:
	if _white == null:
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(img)
	var an: Array = fe.get("anchor", [0, 0])
	var origin := -Vector2(float(an[0]), float(an[1]))
	var glow := Node2D.new()
	glow.name = "Lights"
	var mat := ShaderMaterial.new()
	mat.shader = FLAME_SHADER
	mat.set_shader_parameter("core_px", FLAME_SIZE)
	glow.material = mat
	var lights: Array = fe["lights"]
	glow.draw.connect(func():
		for i in lights.size():
			var l: Dictionary = lights[i]
			var p := origin + Vector2(float(l["p"][0]), float(l["p"][1]))
			var c := Color(str(l.get("color", "#ffc870")))
			var r := float(l.get("r", 10))
			var seed := fmod(float(i) * 0.137 + float(absi(hash(str(data.get("id", ""))))) * 0.0001, 1.0)
			glow.draw_texture_rect(_white, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(c, seed * 0.3))
			if str(l.get("kind", "flame")) == "flame":
				# the core stands on the wick: its bottom sits just above the light point
				var fs := FLAME_SIZE
				glow.draw_texture_rect(_white, Rect2(p + Vector2(-fs.x * 0.5, -fs.y + 1.0), fs), false, Color(c, 0.34 + seed * 0.3))
	)
	add_child(glow)


func _apply_hover() -> void:
	if _furn_mat == null:
		return
	_furn_mat.set_shader_parameter("hover", 1.0 if highlighted and interactive() else 0.0)
	var see_through := obj_type() == "door" and not str(data.get("furniture", "")).begins_with("stairs")
	var a := (1.0 if highlighted else DOOR_ALPHA) if see_through else 1.0
	if obj_type() == "inner_door":
		a = 0.14 if door_open else 1.0     # swung open: just a hint of the frame
	_furn_mat.set_shader_parameter("alpha", a)


func refresh_look() -> void:
	_apply_hover()
	queue_redraw()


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
			if obj_type() == "inner_door" and door_locked:
				_draw_lock(Vector2(0, -float(an[1]) * 0.55))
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
			pass   # drawn by the gateway sprite and its portal layers
		"pickup":
			var s := 6.0 + sin(_t * 4.0) * 1.5
			draw_colored_polygon(PackedVector2Array([Vector2(0, -12 - s), Vector2(s * 0.5, -12), Vector2(0, -12 + s), Vector2(-s * 0.5, -12)]), c)
			draw_colored_polygon(PackedVector2Array([Vector2(-s, -12), Vector2(0, -12 - s * 0.4), Vector2(s, -12), Vector2(0, -12 + s * 0.4)]), c.lightened(0.3))
		"barrier":
			_draw_veil(c)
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


## A veil of silent light hung across the way: rippling vertical folds that fade
## upward, bright seams sliding down and a glow where it meets the ground.
## "axis": "y" (default, across a road running along x) or "x".
func _draw_veil(c: Color) -> void:
	var along_y := str(data.get("axis", "y")) == "y"
	var reach: Array = data.get("reach", [0, 0])
	var umin := -float(reach[0]) - 0.6
	var umax := float(reach[1]) + 0.6
	var mid := (umin + umax) * 0.5
	var span := (umax - umin) * 0.5
	var hgt := 84.0
	var n := int(ceil((float(reach[1]) + float(reach[0]) + 1.2) * 12.0))
	var pt := func(u: float, z: float) -> Vector2:
		var base := Iso.to_screen(Vector2(0, u) if along_y else Vector2(u, 0))
		return base + Vector2(sin(_t * 1.6 + u * 9.0) * 2.0 * (z / hgt), -z)
	for i in n:
		var u0 := umin + (umax - umin) * i / n
		var u1 := umin + (umax - umin) * (i + 1) / n
		var fold := 0.55 + 0.45 * sin(_t * 2.2 + i * 0.9)
		var h0 := hgt * (0.82 + 0.18 * sin(_t * 1.3 + i * 0.7))
		var h1 := hgt * (0.82 + 0.18 * sin(_t * 1.3 + (i + 1) * 0.7))
		var edge := 1.0 - absf((u0 + u1) * 0.5 - mid) / span     # fades at the sides
		var a := 0.8 * fold * clampf(edge * 1.6, 0.0, 1.0)
		draw_polygon(PackedVector2Array([pt.call(u0, 0.0), pt.call(u1, 0.0), pt.call(u1, h1), pt.call(u0, h0)]),
			PackedColorArray([Color(c.lightened(0.2), a), Color(c.lightened(0.2), a), Color(c, 0.0), Color(c, 0.0)]))
	for i in 9:
		var u := umin + 0.2 + (umax - umin - 0.4) * fmod(i * 0.41 + 0.13, 1.0)
		var k := fmod(_t * 0.45 + i * 0.27, 1.0)
		var top := hgt * (1.0 - k)
		draw_line(pt.call(u, top), pt.call(u, maxf(top - 18.0, 0.0)), Color(1, 0.92, 1, 0.75 * sin(k * PI)), 1.5)
	var glow := PackedVector2Array()
	for j in 20:
		var ang := TAU * j / 20.0
		glow.append(Iso.to_screen((Vector2(0, mid + cos(ang) * span) if along_y else Vector2(mid + cos(ang) * span, 0)) + Vector2(sin(ang), sin(ang)) * 0.18))
	draw_colored_polygon(glow, Color(c.lightened(0.3), 0.22 + 0.08 * sin(_t * 2.0)))


## A small padlock on a locked door.
func _draw_lock(p: Vector2) -> void:
	draw_arc(p + Vector2(0, -5), 4.5, PI, TAU, 10, Color("#2b2233"), 3.0)
	draw_arc(p + Vector2(0, -5), 4.5, PI, TAU, 10, Color("#fdd179"), 1.5)
	draw_rect(Rect2(p + Vector2(-6, -5), Vector2(12, 10)), Color("#2b2233"))
	draw_rect(Rect2(p + Vector2(-5, -4), Vector2(10, 8)), Color("#e0a33a"))
	draw_rect(Rect2(p + Vector2(-1, -2), Vector2(2, 4)), Color("#2b2233"))


## Gateway portal (exits). Matches gate_arch in tools/blender/build_house_furniture.py:
## pillars' inner faces at +-ARCH_R, arch springing at ARCH_SPRING (Blender units,
## one tile = 2 units). Drawn additively on two layers: behind the arch (ground
## glow and the shimmering membrane) and in front (motes drifting out).
const ARCH_R := 0.66
const ARCH_SPRING := 2.0
const Z_PX := 64.0 / (2.0 * sqrt(2.0)) * 0.8660254   # screen px per Blender unit of height
var _portal_back: Node2D
var _portal_front: Node2D


func _add_portal() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_portal_back = Node2D.new()
	_portal_back.show_behind_parent = true
	_portal_back.material = add
	_portal_back.draw.connect(_draw_portal_back)
	add_child(_portal_back)
	_portal_front = Node2D.new()
	_portal_front.material = add
	_portal_front.draw.connect(_draw_portal_front)
	add_child(_portal_front)


## A point in the arch opening: a = along the arch (Blender units), z = height.
func _arch_pt(a: float, z: float) -> Vector2:
	var along := Vector2(0, a * 0.5) if exit_dir.x != 0.0 else Vector2(a * 0.5, 0)
	return Iso.to_screen(along) + Vector2(0, -z * Z_PX)


func _arch_outline(scale: float) -> PackedVector2Array:
	var r := ARCH_R * scale
	var pts := PackedVector2Array()
	pts.append(_arch_pt(-r, 0.0))
	for i in 17:
		var ang := PI - PI * i / 16.0
		pts.append(_arch_pt(cos(ang) * r, ARCH_SPRING * (0.55 + 0.45 * scale) + sin(ang) * r))
	pts.append(_arch_pt(r, 0.0))
	return pts


func _portal_colors() -> Array:
	return [Color(str(data.get("portal_color", "#ffc86b"))), Color(str(data.get("portal_edge", "#7fd6ff")))]


func _draw_portal_back() -> void:
	var cols := _portal_colors()
	var core: Color = cols[0]
	var edge: Color = cols[1]
	var t := _t
	# Soft light pooled on the ground: stacked iso ellipses, no outlines.
	for i in 6:
		var k := 1.0 - i / 6.0
		var rr := 18.0 + 30.0 * k
		var pts := PackedVector2Array()
		for j in 24:
			var a := TAU * j / 24.0
			pts.append(Vector2(cos(a) * rr * 1.25, sin(a) * rr * 0.55))
		_portal_back.draw_colored_polygon(pts, Color(core, 0.05 + 0.02 * sin(t * 2.0)))
	# Membrane: an outer haze and a brighter inner veil, breathing slowly.
	var breath := 0.5 + 0.5 * sin(t * 1.7)
	for layer in [[1.0, edge, 0.22], [0.78, core, 0.28], [0.5, core.lerp(Color.WHITE, 0.5), 0.26]]:
		var outline := _arch_outline(float(layer[0]))
		var c: Color = layer[1]
		var colors := PackedColorArray()
		for q in outline:
			var hf := clampf(-q.y / ((ARCH_SPRING + ARCH_R) * Z_PX), 0.0, 1.0)
			colors.append(Color(c, float(layer[2]) * (0.75 + 0.25 * breath) * (1.0 - hf * 0.55)))
		_portal_back.draw_polygon(outline, colors)
	# Swirl: arcs turning inside the opening.
	for k in 3:
		var rr := ARCH_R * (0.3 + 0.22 * k)
		var pts := PackedVector2Array()
		var off := t * (0.9 - 0.25 * k) * (1.0 if k % 2 == 0 else -1.0) + k * 2.0
		for j in 14:
			var a := off + j / 13.0 * PI * 1.1
			pts.append(_arch_pt(cos(a) * rr, ARCH_SPRING * 0.78 + sin(a) * rr * 1.25))
		_portal_back.draw_polyline(pts, Color(edge.lerp(Color.WHITE, 0.4), 0.35), 1.5)


func _draw_portal_front() -> void:
	var cols := _portal_colors()
	var core: Color = cols[0]
	var sd := Iso.to_screen(exit_dir).normalized()
	# Motes leave through the gate toward the way out, and drift upward.
	for i in 9:
		var k := fmod(_t * 0.35 + i / 9.0, 1.0)
		var a := (fmod(i * 0.618, 1.0) * 2.0 - 1.0) * ARCH_R * 0.8
		var z := 0.3 + fmod(i * 0.37, 1.0) * ARCH_SPRING * 1.1 + k * 0.6
		var pos := _arch_pt(a, z) + sd * (k - 0.3) * 26.0
		var al := sin(k * PI)
		_portal_front.draw_circle(pos, 1.4 + al, Color(core.lerp(Color.WHITE, 0.5), 0.7 * al))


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
