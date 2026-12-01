extends Node2D
## A character or creature on the isometric map. Movement is tile based with
## smooth interpolation; appearance is drawn by CharacterArt so clothing
## changes show up immediately.

const Iso = preload("res://scripts/world/iso.gd")
const CharacterArt = preload("res://scripts/ui/character_art.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")

signal step_finished(tile: Vector2i)
signal arrived(tile: Vector2i)

var char_id := ""
var kind := "npc"                 # player | npc | enemy
var tile := Vector2i.ZERO
var fpos := Vector2.ZERO
var path: Array = []
var speed := 3.0
var home := Vector2i.ZERO
var wander_radius := 1
var wander_rect := Rect2i()       # routine room: wandering stays inside it
var activity := ""                # routine activity ("sleep", "cooking", ...) shown under the name
var highlighted := false

# Enemy data
var enemy_def: Dictionary = {}
var hp := 0.0
var max_hp := 0.0
var stun := 0.0
var flash := 0.0
var repath_t := 0.0

var _bob := 0.0
var _facing := Vector2(0, 1)       # screen-space direction the sprite looks
var _anim := 0.0
var _frame := -1

# Placeholder map sprites (assets/characters/template, ErisEsra's character
# template): 48 px cells, 4 frames per row, rows front / front-side / side /
# back-side / back, facing right (mirrored for left). Tinted per character.
const CELL := 48
const FEET_Y := 47.0
const HEAD_Y := 32.0                # top of the head in the cell (16x16 sprites)
const SPRITE_SCALE := 2.0
static var _sheets := {}


static func _sheet(n: String) -> Texture2D:
	if not _sheets.has(n):
		_sheets[n] = Assets.texture("characters/template/%s.png" % n)
	return _sheets[n]


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func place(t: Vector2i) -> void:
	tile = t
	fpos = Vector2(t)
	path.clear()
	_sync()


func set_path(p: Array) -> void:
	path = p.duplicate()
	if not path.is_empty() and Vector2i(path[0]) == tile and fpos.distance_to(Vector2(tile)) < 0.01:
		path.pop_front()
	# Re-pathing in the middle of a step: the new path starts at the tile we
	# are leaving. Skip points that lie behind us so we never turn back.
	while path.size() >= 2:
		var a := Vector2(path[0])
		var b := Vector2(path[1])
		if fpos.distance_to(b) <= a.distance_to(b) + 0.01 and fpos.distance_to(a) > 0.01:
			path.pop_front()
		else:
			break
	if path.is_empty():
		arrived.emit(tile)


func stop() -> void:
	path.clear()
	fpos = Vector2(tile) if fpos.distance_to(Vector2(tile)) < 0.5 else fpos


func is_moving() -> bool:
	return not path.is_empty()


func _process(delta: float) -> void:
	if flash > 0.0:
		flash -= delta
		queue_redraw()
	if stun > 0.0:
		stun -= delta
		queue_redraw()
		return
	_anim += delta
	if activity == "sleep":
		queue_redraw()
	if path.is_empty():
		if _bob != 0.0:
			_bob = 0.0
			queue_redraw()
		var f := int(_anim * 4.0) % 4
		if f != _frame:
			_frame = f
			queue_redraw()
		return
	var target := Vector2(path[0])
	var step := speed * delta
	var to := target - fpos
	if to.length() > 0.001:
		var sd := Iso.to_screen(fpos + to) - Iso.to_screen(fpos)
		if sd.length() > 0.001:
			_facing = sd.normalized()
	if to.length() <= step:
		fpos = target
		tile = Vector2i(path.pop_front())
		step_finished.emit(tile)
		if path.is_empty():
			arrived.emit(tile)
	else:
		fpos += to.normalized() * step
	_bob += delta * 12.0
	_sync()
	queue_redraw()


func _sync() -> void:
	position = Iso.to_screen(fpos)


func _draw() -> void:
	var lift := absf(sin(_bob)) * 3.0
	draw_colored_polygon(CharacterArt._ellipse(Vector2.ZERO, Vector2(14, 6)), Color(0, 0, 0, 0.28))
	if kind == "enemy":
		_draw_enemy(lift)
		return
	var r := float(Game.model_of(char_id).get("token_radius", 13))
	var walk := _sheet("walk")
	var real_art := str(DB.character(char_id).get("iso_sprite", "")) != "" and Assets.texture(str(DB.character(char_id).get("iso_sprite", ""))) != null
	if walk == null or real_art:
		if highlighted:
			draw_arc(Vector2(0, -r - 6 - lift), r + 5, 0, TAU, 28, Color(1, 0.95, 0.6, 0.9), 2.0)
		CharacterArt.draw_token(self, char_id, Vector2(0, -r - 6 - lift), r)
		_draw_name(-r * 2 - 14 - lift)
		return
	var sc := SPRITE_SCALE * clampf(r / 13.0, 0.8, 1.6)
	if highlighted:
		var ring := PackedVector2Array()
		for i in 33:
			var a := TAU * i / 32.0
			ring.append(Vector2(cos(a) * 17.0, sin(a) * 7.5) * (sc / 2.0))
		draw_polyline(ring, Color(1, 0.92, 0.5, 0.95), 2.0)
	_draw_template(walk, sc)
	_draw_name(-(FEET_Y - HEAD_Y) * sc - 8.0)


## The template sprite, facing _facing, walking or idle, tinted with the character colour.
func _draw_template(walk: Texture2D, sc: float) -> void:
	var moving := not path.is_empty()
	var sheet := walk if moving else _sheet("idle")
	if sheet == null:
		sheet = walk
	var f := _facing
	var row := 2
	if absf(f.x) < 0.3:
		row = 0 if f.y > 0 else 4
	elif absf(f.y) < 0.25:
		row = 2
	else:
		row = 1 if f.y > 0 else 3
	var frame := (int(_anim * speed * 2.6) if moving else int(_anim * 4.0)) % 4
	if activity == "sleep" and not moving:
		frame = 0
	var src := Rect2(frame * CELL, row * CELL, CELL, CELL)
	var tint := Color.WHITE.lerp(CharacterArt.char_color(char_id), 0.62)
	tint.a = 1.0
	if activity == "sleep" and not moving:
		tint = tint.darkened(0.35)
	var flip := f.x < -0.05 and row != 0 and row != 4
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-sc if flip else sc, sc))
	draw_texture_rect_region(sheet, Rect2(-CELL * 0.5, -FEET_Y, CELL, CELL), src, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_name(y: float) -> void:
	if kind != "npc":
		return
	var font: Font = UI.font() if UI.font() != null else ThemeDB.fallback_font
	if activity == "sleep" and path.is_empty():
		# Drifting "z z Z" above the head instead of the name.
		for i in 3:
			var t := fmod(_anim * 0.6 + i / 3.0, 1.0)
			var zp := Vector2(6 + t * 14.0, y + 6 - t * 22.0)
			var a := sin(t * PI)
			draw_string_outline(font, zp, "z" if i < 2 else "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 11 + i * 2, 3, Color(0.16, 0.13, 0.21, 0.8 * a))
			draw_string(font, zp, "z" if i < 2 else "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 11 + i * 2, Color(0.85, 0.9, 1.0, a))
		return
	if activity != "" and path.is_empty():
		draw_string_outline(font, Vector2(-60, y - 13), activity, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, 3, Color(0.16, 0.13, 0.21, 0.85))
		draw_string(font, Vector2(-60, y - 13), activity, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(0.82, 0.78, 0.68))
	draw_string_outline(font, Vector2(-60, y), DB.char_name(char_id), HORIZONTAL_ALIGNMENT_CENTER, 120, 13, 4, Color(0.16, 0.13, 0.21, 0.9))
	draw_string(font, Vector2(-60, y), DB.char_name(char_id), HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(1, 0.96, 0.88))


func _draw_enemy(lift: float) -> void:
	var c := Color(str(enemy_def.get("color", "#6b5b7b")))
	if flash > 0.0:
		c = Color.WHITE
	elif stun > 0.0:
		c = c.lightened(0.35)
	var r := float(enemy_def.get("radius", 12))
	var center := Vector2(0, -r - 4 - lift)
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		var rr := r * (1.25 if i % 2 == 0 else 0.85)
		pts.append(center + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, c)
	draw_circle(center + Vector2(-4, -2), 2.5, Color("#ffde59"))
	draw_circle(center + Vector2(4, -2), 2.5, Color("#ffde59"))
	if max_hp > 0:
		var w := 28.0
		draw_rect(Rect2(-w * 0.5, center.y - r - 12, w, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-w * 0.5, center.y - r - 12, w * clampf(hp / max_hp, 0, 1), 4), Color("#e05a5a"))
