extends Control
## Full-body character portrait (base model + clothing layers). Redraws itself
## whenever that character's appearance changes, in any scene.

const CharacterArt = preload("res://scripts/ui/character_art.gd")

var char_id := ""
var token_mode := false   # draw the small circle token instead (lists)


func _init(id := "", token := false) -> void:
	char_id = id
	token_mode = token


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	Events.appearance_changed.connect(func(id: String):
		if id == char_id:
			queue_redraw()
	)


func set_char(id: String) -> void:
	char_id = id
	queue_redraw()


func _draw() -> void:
	if char_id == "":
		return
	if token_mode:
		var r := minf(size.x, size.y) * 0.4
		CharacterArt.draw_token(self, char_id, size * 0.5, r)
	else:
		CharacterArt.draw_portrait(self, Rect2(Vector2.ZERO, size), char_id)
