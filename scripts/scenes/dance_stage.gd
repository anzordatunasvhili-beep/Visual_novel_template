extends Control
## The dance stage: plays the current move as a layered animation of the
## dancers (base bodies + the clothes they actually wear), from
## assets/dance_art/ (see scripts/ui/layered_art.gd). Between moves it loops
## "idle". With no art yet it shows the blank image for each dancer.

const LayeredArt = preload("res://scripts/ui/layered_art.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")

var dancers: Array = []        # character ids, e.g. ["lirael", "player"] (back to front)
var move_id := "idle"
var root := LayeredArt.DANCE   # tests point this elsewhere
var _frames: Array = []
var _fps := 6.0
var _t := 0.0
var _frame := 0
var _frame_style: StyleBox
var _inner_style: StyleBox


func _init(p_dancers: Array = []) -> void:
	dancers = p_dancers


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_style = UI.style("panel_page", 0)
	var inner := StyleBoxFlat.new()
	inner.bg_color = Color(0.13, 0.11, 0.17, 0.92)
	inner.set_corner_radius_all(4)
	_inner_style = inner
	Events.appearance_changed.connect(func(id: String):
		if id in dancers:
			play(move_id, true))
	play("idle", true)


## Plays a move (looping). variant "miss" uses <move>_miss when it exists.
## Unknown moves fall back to the idle loop.
func play(mid: String, force := false, variant := "") -> void:
	var want := mid + ("_" + variant if variant != "" else "")
	if want == move_id and not force:
		return
	var got: Dictionary = LayeredArt.dance_frames(want, dancers, root)
	if (got["frames"] as Array).is_empty() and variant != "":
		got = LayeredArt.dance_frames(mid, dancers, root)
	if (got["frames"] as Array).is_empty() and mid != "idle":
		got = LayeredArt.dance_frames("idle", dancers, root)
	move_id = want
	_frames = got["frames"]
	_fps = maxf(1.0, float(got["fps"]))
	_t = 0.0
	_frame = 0
	queue_redraw()


func has_art() -> bool:
	return not _frames.is_empty()


func frame_layers() -> Array:
	return _frames[_frame] if not _frames.is_empty() else []


func _process(delta: float) -> void:
	if _frames.size() < 2:
		return
	_t += delta
	var f := int(_t * _fps) % _frames.size()
	if f != _frame:
		_frame = f
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if _frame_style != null:
		draw_style_box(_frame_style, r)
	var inner := r.grow(-12.0)
	draw_style_box(_inner_style, inner)
	var stage := inner.grow(-10.0)
	if not _frames.is_empty():
		LayeredArt.draw_layers(self, _frames[_frame], stage)
		return
	# No art yet: a blank card per dancer, side by side.
	var blank := LayeredArt.blank()
	if blank == null or dancers.is_empty():
		return
	var w := stage.size.x / dancers.size()
	for i in dancers.size():
		var cell := Rect2(stage.position + Vector2(w * i, 0), Vector2(w, stage.size.y))
		LayeredArt.draw_layers(self, [blank], cell.grow(-6.0))
