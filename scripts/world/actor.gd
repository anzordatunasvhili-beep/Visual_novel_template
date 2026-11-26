extends Node2D
## A character or creature on the isometric map. Movement is tile based with
## smooth interpolation; appearance is drawn by CharacterArt so clothing
## changes show up immediately.

const Iso = preload("res://scripts/world/iso.gd")
const CharacterArt = preload("res://scripts/ui/character_art.gd")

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
var highlighted := false

# Enemy data
var enemy_def: Dictionary = {}
var hp := 0.0
var max_hp := 0.0
var stun := 0.0
var flash := 0.0
var repath_t := 0.0

var _bob := 0.0


func place(t: Vector2i) -> void:
	tile = t
	fpos = Vector2(t)
	path.clear()
	_sync()


func set_path(p: Array) -> void:
	path = p.duplicate()
	if not path.is_empty() and Vector2i(path[0]) == tile and fpos == Vector2(tile):
		path.pop_front()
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
	if path.is_empty():
		if _bob != 0.0:
			_bob = 0.0
			queue_redraw()
		return
	var target := Vector2(path[0])
	var step := speed * delta
	var to := target - fpos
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
	if highlighted:
		draw_arc(Vector2(0, -r - 6 - lift), r + 5, 0, TAU, 28, Color(1, 0.95, 0.6, 0.9), 2.0)
	CharacterArt.draw_token(self, char_id, Vector2(0, -r - 6 - lift), r)
	if kind == "npc":
		var font := ThemeDB.fallback_font
		draw_string(font, Vector2(-60, -r * 2 - 14 - lift), DB.char_name(char_id), HORIZONTAL_ALIGNMENT_CENTER, 120, 12, Color(1, 1, 1, 0.9))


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
