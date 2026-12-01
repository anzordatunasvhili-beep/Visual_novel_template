extends Control
## Visual-novel scene player. Takes over the full screen (the isometric map is
## hidden) and plays a scripted list of steps from data/scenes/*.json:
##
##   {"bg": "backgrounds/x.png", "caption": "Tavern"}      change background
##   {"show": "lirael", "at": "right"}                     show portrait (left/center/right)
##   {"hide": "lirael"}
##   "face": "angry" on a show/say step (or {"who": id, "face": ...}) switches
##   that character's expression (see "expressions" in characters.json)
##   {"say": "lirael", "text": "..."}                      dialogue line ("narrator" for narration)
##   {"choice": [{"text", "if", "require", "effects", "goto"}]}
##   {"effects": {...}}                                    Rules.apply
##   {"label": "name"} / {"goto": "name", "if": {...}}
##   {"dance": {...config}}                                play a dance, then resume
##   {"end": true}
## Any step can carry "if" to make it conditional.

const UI = preload("res://scripts/ui/ui_theme.gd")
const CharacterPortrait = preload("res://scripts/ui/character_portrait.gd")

signal finished
signal request_dance(config: Dictionary)

var scene_id := ""
var scene: Dictionary = {}
var steps: Array = []
var labels: Dictionary = {}
var ip := 0
var waiting_choice := false
var waiting_dance := false
var current_speaker := ""

var _bg_holder: Control
var _portraits: Dictionary = {}       # slot -> CharacterPortrait
var _shown: Dictionary = {}           # char_id -> slot
var _box: PanelContainer
var _name: Label
var _text: RichTextLabel
var _choices: VBoxContainer
var _hint: Label
var _typing_tween: Tween


func setup(id_or_scene, fallback_bg := "", fallback_caption := "") -> void:
	if typeof(id_or_scene) == TYPE_DICTIONARY:
		scene = id_or_scene
		scene_id = str(scene.get("id", "dynamic"))
	else:
		scene_id = str(id_or_scene)
		scene = DB.scene(scene_id)
	if not scene.has("background") and fallback_bg != "":
		scene["background"] = fallback_bg
		scene["caption"] = fallback_caption
	steps = scene.get("steps", [])
	for i in steps.size():
		if steps[i].has("label"):
			labels[str(steps[i]["label"])] = i


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg_holder = Control.new()
	_bg_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg_holder)
	_set_bg(str(scene.get("background", "")), str(scene.get("caption", scene.get("title", ""))))

	# Portrait slots keep fixed rects so real art drops in without layout changes.
	var slots := {"left": [0.02, 0.36], "center": [0.32, 0.68], "right": [0.64, 0.98]}
	for s in slots:
		var p := CharacterPortrait.new()
		p.anchor_left = slots[s][0]
		p.anchor_right = slots[s][1]
		p.anchor_top = 0.1
		p.anchor_bottom = 0.98
		p.visible = false
		p.face_toward = {"left": "right", "right": "left"}.get(s, "")
		p.bust_bottom = (0.75 - p.anchor_top) / (p.anchor_bottom - p.anchor_top)   # just under the box top (0.72)
		add_child(p)
		_portraits[s] = p

	_box = PanelContainer.new()
	_box.anchor_left = 0.03
	_box.anchor_right = 0.97
	_box.anchor_top = 0.72
	_box.anchor_bottom = 0.97
	_box.add_theme_stylebox_override("panel", UI.style("panel_page", 18))
	UI.pixel(_box)
	add_child(_box)
	var v := VBoxContainer.new()
	_box.add_child(v)
	_name = UI.label("", 20, UI.ACCENT)
	v.add_child(_name)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 19)
	_text.add_theme_font_size_override("italics_font_size", 19)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_text)
	_hint = UI.label("▼ click / space", 12, UI.MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(_hint)

	_choices = VBoxContainer.new()
	_choices.anchor_left = 0.25
	_choices.anchor_right = 0.75
	_choices.anchor_top = 0.25
	_choices.anchor_bottom = 0.68
	_choices.alignment = BoxContainer.ALIGNMENT_END
	_choices.add_theme_constant_override("separation", 8)
	UI.pixel(_choices)
	add_child(_choices)
	_run()


func _set_bg(path: String, caption: String) -> void:
	UI.clear(_bg_holder)
	var vis := Assets.make_visual(path, caption if caption != "" else "Scene background", "")
	vis.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_holder.add_child(vis)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_advance()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("advance"):
		_advance()
		get_viewport().set_input_as_handled()


func _advance() -> void:
	if waiting_choice or waiting_dance:
		return
	if _typing_tween != null and _typing_tween.is_running():
		_typing_tween.kill()
		_text.visible_ratio = 1.0
		return
	_run()


func _run() -> void:
	while ip < steps.size():
		var s: Dictionary = steps[ip]
		ip += 1
		if s.has("label"):
			continue
		if s.has("if") and not Rules.check(s["if"]):
			continue
		if s.has("goto"):
			ip = int(labels.get(str(s["goto"]), steps.size()))
			continue
		if s.has("bg"):
			_set_bg(str(s["bg"]), str(s.get("caption", "")))
		if s.has("show"):
			_show(str(s["show"]), str(s.get("at", "right")))
		if s.has("hide"):
			_hide(str(s["hide"]))
		if s.has("face"):
			_set_face(str(s.get("show", s.get("say", s.get("who", "")))), str(s["face"]))
		if s.has("effects"):
			Rules.apply(s["effects"])
		if s.has("dance"):
			waiting_dance = true
			visible = false
			request_dance.emit(s["dance"])
			return
		if s.has("say"):
			_say(str(s["say"]), str(s.get("text", "")))
			return
		if s.has("choice"):
			_show_choices(s["choice"])
			return
		if s.has("end"):
			break
	_finish()


func resume_after_dance() -> void:
	waiting_dance = false
	visible = true
	_run()


func _show(id: String, at: String) -> void:
	if _shown.has(id):
		_portraits[_shown[id]].visible = false
	var p: CharacterPortrait = _portraits.get(at, _portraits["right"])
	p.set_char(id)
	p.visible = true
	_shown[id] = at
	p.modulate.a = 0.0
	create_tween().tween_property(p, "modulate:a", 1.0, 0.25)


## Changes a shown character's expression; it stays until changed again
## ("" or "default" goes back to the default portrait).
func _set_face(id: String, face: String) -> void:
	if _shown.has(id):
		var p: CharacterPortrait = _portraits[_shown[id]]
		p.set_expression("" if face == "default" else face)


func _hide(id: String) -> void:
	if _shown.has(id):
		_portraits[_shown[id]].visible = false
		_shown.erase(id)


func _say(who: String, text: String) -> void:
	current_speaker = who
	_choices.visible = false
	_box.visible = true
	if who == "player":
		_name.text = str(DB.cfg("player_name", "You"))
	else:
		_name.text = DB.char_name(who)
	var body := substitute(text)
	_text.text = "[i]%s[/i]" % body if who == "narrator" else body
	# Dim everyone who isn't speaking.
	for id in _shown:
		var p: Control = _portraits[_shown[id]]
		p.modulate = Color.WHITE if (id == who or who == "narrator") else Color(0.6, 0.6, 0.65)
	_text.visible_ratio = 0.0
	_typing_tween = create_tween()
	_typing_tween.tween_property(_text, "visible_ratio", 1.0, clampf(body.length() * 0.018, 0.15, 2.0))


func _show_choices(choices: Array) -> void:
	waiting_choice = true
	_hint.visible = false
	UI.clear(_choices)
	_choices.visible = true
	for c in choices:
		if c.has("if") and not Rules.check(c["if"]):
			continue
		var req = c.get("require", null)
		var ok := Rules.check(req)
		var label := substitute(str(c.get("text", "...")))
		if req != null and typeof(req) == TYPE_DICTIONARY and req.has("stat"):
			var parts: Array = []
			for s in req["stat"]:
				parts.append("%s %d" % [DB.stat_name(str(s)), int(req["stat"][s])])
			label = "[%s] %s" % [", ".join(parts), label]
		var b := UI.button(label, _pick.bind(c), not ok, Rules.explain(req) if not ok else "")
		b.add_theme_font_size_override("font_size", 18)
		b.custom_minimum_size.y = 44
		_choices.add_child(b)


func _pick(c: Dictionary) -> void:
	waiting_choice = false
	_hint.visible = true
	_choices.visible = false
	Rules.apply(c.get("effects", {}))
	if c.has("goto"):
		ip = int(labels.get(str(c["goto"]), steps.size()))
	_run()


func _finish() -> void:
	if scene_id != "" and scene_id != "dynamic":
		Game.set_flag("seen_" + scene_id)
	Rules.apply(scene.get("on_end", {}))
	finished.emit()


static func substitute(text: String) -> String:
	return text.replace("{player}", str(DB.cfg("player_name", "You")))
