extends Node2D
## A pre-rendered tree or street lamp in the y-sorted layer, drawn with
## shaders/prop.gdshader (canopy tint, wind sway, snow, fruit, lamp glow and a
## tuft of grass in front of the base).

const Iso = preload("res://scripts/world/iso.gd")
const SHADER := preload("res://shaders/prop.gdshader")

var tex: Texture2D
var anchor := Vector2.ZERO
var scale_f := 1.0
var flip := false


## entry: a variant from props.json; opts: canopy, fruit, seed, grass (PackedColorArray of 4, or empty)
static func make(entry: Dictionary, opts: Dictionary) -> Node2D:
	var t := Assets.texture(str(entry.get("sprite", "")))
	if t == null:
		return null
	var p = load("res://scripts/world/prop_sprite.gd").new()
	p.tex = t
	var an: Array = entry.get("anchor", [0, 0])
	p.anchor = Vector2(float(an[0]), float(an[1]))
	p.scale_f = float(opts.get("scale", 1.0))
	p.flip = bool(opts.get("flip", false))
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	var data := Assets.texture(str(entry.get("data", "")))
	if data != null:
		mat.set_shader_parameter("data_tex", data)
	var c: Color = opts.get("canopy", Color.WHITE)
	mat.set_shader_parameter("canopy_tint", Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("fruit", 1.0 if opts.get("fruit", false) else 0.0)
	var fc: Array = DB.vegetation.get("fruit_colors", ["#d8423a"])
	mat.set_shader_parameter("fruit_color", Color(str(fc[int(float(opts.get("seed", 0.0)) * fc.size()) % fc.size()])))
	mat.set_shader_parameter("seed", float(opts.get("seed", 0.0)))
	mat.set_shader_parameter("base_uv", p.anchor / Vector2(t.get_size()))
	mat.set_shader_parameter("sway_amp", float(opts.get("sway", 2.5)))
	var grass: PackedColorArray = opts.get("grass", PackedColorArray())
	mat.set_shader_parameter("grass_on", 1.0 if grass.size() >= 4 else 0.0)
	if grass.size() >= 4:
		mat.set_shader_parameter("grass", grass)
	p.material = mat
	return p


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _draw() -> void:
	if tex == null:
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-scale_f if flip else scale_f, scale_f))
	draw_texture(tex, -anchor)
	draw_set_transform(Vector2.ZERO)
