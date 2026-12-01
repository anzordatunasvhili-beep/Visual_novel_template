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


var expression := ""      # face from the character's "expressions" ("" = default)
var face_toward := ""     # "left"/"right": mirror art that would look away
## Bust portraits ("portrait_bust": true) end at this fraction of the slot
## height, so a dialogue box can hide their cut-off edge (1.0 = slot bottom).
var bust_bottom := 1.0


func set_char(id: String, expr := "") -> void:
	char_id = id
	expression = expr
	queue_redraw()


func set_expression(expr: String) -> void:
	if expr != expression:
		expression = expr
		queue_redraw()


func _draw() -> void:
	if char_id == "":
		return
	if token_mode:
		var r := minf(size.x, size.y) * 0.4
		CharacterArt.draw_token(self, char_id, size * 0.5, r)
	else:
		var r := Rect2(Vector2.ZERO, size)
		# Bust art ("portrait_bust": true) ends just under the dialogue box top.
		if DB.character(char_id).get("portrait_bust", false):
			r.size.y *= bust_bottom
		CharacterArt.draw_portrait(self, r, char_id, expression, face_toward)
