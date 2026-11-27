extends Control
## Exploration HUD: clock, location, money, stamina/magic bars, menu buttons,
## hover tooltip and toast notifications.

const UI = preload("res://scripts/ui/ui_theme.gd")

signal menu_pressed(menu: String)

var _time: Label
var _place: Label
var _money: Label
var _stamina: ProgressBar
var _stamina_l: Label
var _mana: ProgressBar
var _mana_l: Label
var _hover: Label
var _toasts: VBoxContainer
var _quest: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var top := PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 8
	top.offset_right = -8
	top.offset_top = 6
	add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	top.add_child(row)
	_time = UI.label("", 15, UI.ACCENT)
	row.add_child(_time)
	_place = UI.label("", 15)
	_place.custom_minimum_size.x = 120
	row.add_child(_place)
	_money = UI.label("", 15, Color("#ffd36b"))
	row.add_child(_money)
	row.add_child(UI.label("Stamina", 13, UI.MUTED))
	_stamina = UI.bar(UI.STAMINA, 1, 1)
	_stamina.custom_minimum_size = Vector2(70, 12)
	_stamina.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_stamina)
	_stamina_l = UI.label("", 13)
	row.add_child(_stamina_l)
	row.add_child(UI.label("Magic", 13, UI.MUTED))
	_mana = UI.bar(UI.MANA, 1, 1)
	_mana.custom_minimum_size = Vector2(56, 12)
	_mana.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_mana)
	_mana_l = UI.label("", 13)
	row.add_child(_mana_l)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	for entry in [["Bag", "inventory", "I"], ["Wardrobe", "wardrobe", "C"], ["Stats", "stats", "K"],
			["Bonds", "bonds", "B"], ["Quests", "quests", "J"], ["Save", "save", "F5"]]:
		var b := UI.button(entry[0], _emit_menu.bind(entry[1]), false, "%s (%s)" % [entry[0], entry[2]])
		b.add_theme_font_size_override("font_size", 14)
		row.add_child(b)

	_quest = UI.label("", 14, UI.MUTED)
	_quest.position = Vector2(14, 62)
	_quest.autowrap_mode = TextServer.AUTOWRAP_WORD
	_quest.size = Vector2(420, 40)
	add_child(_quest)

	_hover = UI.label("", 15)
	_hover.add_theme_color_override("font_outline_color", Color.BLACK)
	_hover.add_theme_constant_override("outline_size", 5)
	add_child(_hover)

	_toasts = VBoxContainer.new()
	_toasts.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toasts.offset_left = 12
	_toasts.offset_bottom = -40
	_toasts.offset_top = -300
	_toasts.offset_right = 520
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)

	var help := UI.label("WASD / click: move   E / click: interact   R: Resonance Pulse   Esc: close", 13, UI.MUTED)
	help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -560
	help.offset_top = -26
	help.offset_right = -12
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(help)

	Events.time_changed.connect(func(_d, _h, _m): _refresh())
	Events.money_changed.connect(func(_m): _refresh())
	Events.weather_changed.connect(func(_k): _refresh())
	Events.stats_changed.connect(_refresh)
	Events.map_changed.connect(func(_id): _refresh())
	Events.quest_updated.connect(func(_id): _refresh())
	Events.notify.connect(toast)
	_refresh()


func _emit_menu(m: String) -> void:
	menu_pressed.emit(m)


func _refresh() -> void:
	if not Game.started:
		return
	_time.text = "Day %d  %02d:%02d  %s  %s" % [Game.day, Game.hour, Game.minute, Game.time_of_day(), Weather.display_name()]
	_place.text = str(DB.map(Game.current_map).get("name", Game.current_map))
	_money.text = "%d coins" % Game.money
	_stamina.max_value = Game.max_stamina()
	_stamina.value = Game.stamina_now
	_stamina_l.text = "%d/%d" % [int(Game.stamina_now), int(Game.max_stamina())]
	_mana.max_value = maxf(Game.max_mana(), 1.0)
	_mana.value = Game.mana_now
	_mana_l.text = "%d/%d" % [int(Game.mana_now), int(Game.max_mana())] if Game.has_flag("learned_resonance") else "sealed"
	_quest.text = _current_objective()


func _current_objective() -> String:
	for qid in Game.quests:
		if not Game.quest_active(qid):
			continue
		var def: Dictionary = DB.quests.get(qid, {})
		if def.get("main", false):
			var stages: Array = def.get("stages", [])
			return "◆ %s: %s" % [def.get("title", qid), stages[Game.quest_stage(qid)].get("text", "")]
	return ""


## Hides the exploration widgets during dance / visual-novel scenes while
## keeping toast notifications visible.
func set_exploring(on: bool) -> void:
	for c in get_children():
		if c != _toasts:
			c.visible = on
	if on:
		_hover.visible = _hover.text != ""


func set_hover(text: String) -> void:
	_hover.text = text
	_hover.visible = text != ""


func _process(_delta: float) -> void:
	if _hover.visible:
		_hover.position = get_local_mouse_position() + Vector2(16, 12)


func toast(text: String) -> void:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UI.box(Color(0.12, 0.09, 0.15, 0.88), UI.BORDER, 1, 6, 6))
	var l := UI.label(text, 14)
	p.add_child(l)
	_toasts.add_child(p)
	while _toasts.get_child_count() > 6:
		_toasts.get_child(0).free()
	var tw := p.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)
