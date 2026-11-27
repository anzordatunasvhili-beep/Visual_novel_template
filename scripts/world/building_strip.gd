extends Node2D
## One vertical slice (one tile column wide) of a pre-rendered building sprite.
## A building is drawn as several strips, each y-sorted by the front-most tile
## of its column, so characters correctly pass in front of and behind it.

const Iso = preload("res://scripts/world/iso.gd")
const SHADER := preload("res://shaders/building.gdshader")

var tex: Texture2D
var src := Rect2()      # region of the sprite
var dest := Rect2()     # where it goes, relative to this node


## Builds the strips for a building entry of data/buildings.json. Returns the
## nodes (to add to the y-sorted layer) and the shared material, or [] when the
## sprite is missing.
static func make_strips(b: Dictionary) -> Array:
	var t := Assets.texture(str(b.get("sprite", "")))
	if t == null:
		return []
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	var lights := Assets.texture(str(b.get("lights", "")))
	if lights != null:
		mat.set_shader_parameter("lights_tex", lights)
	var bdata := Assets.texture(str(b.get("data", "")))
	if bdata != null:
		mat.set_shader_parameter("data_tex", bdata)
	var door := Assets.texture(str(b.get("door_mask", "")))
	if door != null:
		mat.set_shader_parameter("door_tex", door)
	var x0 := int(b["x"])
	var y0 := int(b["y"])
	var w := int(b["w"])
	var h := int(b["h"])
	var anchor: Array = b.get("anchor", [0, 0])
	var top_left := Iso.to_screen(Vector2(x0, y0)) - Vector2(float(anchor[0]), float(anchor[1]))
	var size := Vector2(t.get_width(), t.get_height())
	var uv := func(p: Vector2) -> Vector2: return (p - top_left) / size
	mat.set_shader_parameter("base_l", uv.call(Iso.to_screen(Vector2(x0 - 0.5, y0 + h - 0.5))))
	mat.set_shader_parameter("base_b", uv.call(Iso.to_screen(Vector2(x0 + w - 0.5, y0 + h - 0.5))))
	mat.set_shader_parameter("base_r", uv.call(Iso.to_screen(Vector2(x0 + w - 0.5, y0 - 0.5))))
	var k_min := x0 - (y0 + h - 1)
	var k_max := (x0 + w - 1) - y0
	var out: Array = []
	for k in range(k_min, k_max + 1):
		var sx0 := (k * Iso.TILE_W * 0.5 - Iso.TILE_W * 0.25) if k > k_min else top_left.x
		var sx1 := (k * Iso.TILE_W * 0.5 + Iso.TILE_W * 0.25) if k < k_max else top_left.x + size.x
		sx0 = maxf(sx0, top_left.x)
		sx1 = minf(sx1, top_left.x + size.x)
		if sx1 <= sx0:
			continue
		# Front-most tile of this column inside the footprint sorts the strip.
		var gy := mini(y0 + h - 1, x0 + w - 1 - k)
		var gx := gy + k
		var s = load("res://scripts/world/building_strip.gd").new()
		s.tex = t
		s.material = mat
		s.position = Iso.to_screen(Vector2(gx, gy)) + Vector2(0, -1)
		s.src = Rect2(sx0 - top_left.x, 0, sx1 - sx0, size.y)
		s.dest = Rect2(Vector2(sx0, top_left.y) - s.position, Vector2(sx1 - sx0, size.y))
		out.append(s)
	return out


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _draw() -> void:
	if tex != null:
		draw_texture_rect_region(tex, dest, src)
