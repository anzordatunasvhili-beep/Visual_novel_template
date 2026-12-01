extends Control
## Exploration HUD in the pixel-art kit:
##  * top left: the sky dial (time of day + weather) with day / time / place ribbons
##    and the current main objective on a tag below;
##  * top centre: a paper card with coins (spinning coin), stamina and magic;
##  * top right: icon menu buttons;
##  * hover tooltip on paper, toast notes, and the controls hint.

const UI = preload("res://scripts/ui/ui_theme.gd")

signal menu_pressed(menu: String)

var _dial: TextureRect
var _day: Label
var _clock: Label
var _period: Label
var _place: Label
var _money: Label
var _coin: TextureRect
var _stamina: ProgressBar
var _stamina_l: Label
var _mana: ProgressBar
var _mana_l: Label
var _hover_box: PanelContainer
var _hover: Label
var _toasts: VBoxContainer
var _quest_box: PanelContainer
var _quest: Label
var _coin_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	UI.pixel(self)

	# --- clock: dial + ribbons --------------------------------------------------
	# Clock row and the objective note share one column, so they never overlap.
	var left := VBoxContainer.new()
	left.position = Vector2(10, 8)
	left.add_theme_constant_override("separation", 6)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(left)
	var clock := HBoxContainer.new()
	clock.add_theme_constant_override("separation", 6)
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(clock)
	_dial = TextureRect.new()
	_dial.custom_minimum_size = Vector2(96, 96)
	_dial.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_dial.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dial.mouse_filter = Control.MOUSE_FILTER_STOP
	clock.add_child(_dial)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 2)
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	clock.add_child(lines)
	var top_tag := _tag("tag_navy")
	lines.add_child(top_tag)
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 10)
	top_tag.add_child(tr)
	_day = UI.label("", 17, UI.LIGHT)
	tr.add_child(_day)
	_clock = UI.label("", 17, Color("#fdd179"))
	tr.add_child(_clock)
	var mid_tag := _tag("tag_cream")
	lines.add_child(mid_tag)
	_period = UI.label("", 15)
	mid_tag.add_child(_period)
	var place_tag := _tag("pill_cream")
	lines.add_child(place_tag)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 4)
	place_tag.add_child(ph)
	ph.add_child(UI.icon("icon_pin", 18))
	_place = UI.label("", 15)
	ph.add_child(_place)

	_quest_box = UI.paper("panel_card", 6)
	_quest_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_quest_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_quest_box)
	var qh := HBoxContainer.new()
	qh.add_theme_constant_override("separation", 6)
	_quest_box.add_child(qh)
	qh.add_child(UI.icon("icon_quest", 26))
	_quest = UI.label("", 14)
	_quest.autowrap_mode = TextServer.AUTOWRAP_WORD
	_quest.custom_minimum_size.x = 330
	qh.add_child(_quest)

	# --- resources card -----------------------------------------------------------
	var res := UI.paper("panel_card", 8)
	res.set_anchors_preset(Control.PRESET_CENTER_TOP)
	res.offset_left = -230
	res.offset_right = 230
	res.offset_top = 8
	add_child(res)
	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 8)
	res.add_child(rr)
	_coin = UI.icon("coin", 26)
	_coin.mouse_filter = Control.MOUSE_FILTER_STOP
	_coin.tooltip_text = "Coins"
	rr.add_child(_coin)
	_money = UI.label("", 18, UI.GOLD)
	_money.custom_minimum_size.x = 52
	rr.add_child(_money)
	rr.add_child(_res_icon("potion_green", "Stamina"))
	_stamina = UI.bar(UI.STAMINA, 1, 1, 14)
	_stamina.custom_minimum_size.x = 78
	_stamina.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rr.add_child(_stamina)
	_stamina_l = UI.label("", 14)
	rr.add_child(_stamina_l)
	rr.add_child(_res_icon("potion_blue", "Magic"))
	_mana = UI.bar(UI.MANA, 1, 1, 14)
	_mana.custom_minimum_size.x = 64
	_mana.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rr.add_child(_mana)
	_mana_l = UI.label("", 14)
	rr.add_child(_mana_l)

	# --- menu buttons ---------------------------------------------------------------
	var menu := HBoxContainer.new()
	menu.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu.offset_left = -300
	menu.offset_right = -10
	menu.offset_top = 10
	menu.alignment = BoxContainer.ALIGNMENT_END
	menu.add_theme_constant_override("separation", 4)
	add_child(menu)
	for entry in [["Bag", "inventory", "I", "bag"], ["Wardrobe", "wardrobe", "C", "chest"], ["Stats", "stats", "K", "icon_star_badge"],
			["Bonds", "bonds", "B", "icon_bonds"], ["Quests", "quests", "J", "icon_quest"], ["Save", "save", "F5", "icon_book"]]:
		menu.add_child(UI.icon_button(entry[3], _emit_menu.bind(entry[1]), "%s (%s)" % [entry[0], entry[2]], 46))

	# --- hover tooltip, toasts, help ---------------------------------------------------
	_hover_box = UI.paper("panel_card", 4)
	_hover_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_box.visible = false
	add_child(_hover_box)
	_hover = UI.label("", 15)
	_hover_box.add_child(_hover)

	_toasts = VBoxContainer.new()
	_toasts.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toasts.offset_left = 12
	_toasts.offset_bottom = -40
	_toasts.offset_top = -300
	_toasts.offset_right = 520
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)

	var help := UI.world_label("WASD / click: move   E / click: interact   R: Resonance Pulse   Esc: close", 14)
	help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -620
	help.offset_top = -28
	help.offset_right = -12
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(help)

	Events.time_changed.connect(func(_d, _h, _m): _refresh())
	Events.money_changed.connect(func(_m): _refresh())
	Events.weather_changed.connect(func(_k): _refresh())
	Events.stats_changed.connect(_refresh)
	Events.map_changed.connect(func(_id): _refresh())
	Events.room_changed.connect(func(_r): _refresh())
	Events.quest_updated.connect(func(_id): _refresh())
	Events.notify.connect(toast)
	_refresh()


func _tag(kind: String) -> PanelContainer:
	var p := UI.paper(kind, 6)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return p


func _res_icon(name: String, tip: String) -> TextureRect:
	var r := UI.icon(name, 26)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	r.tooltip_text = tip
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


func _emit_menu(m: String) -> void:
	menu_pressed.emit(m)


func _refresh() -> void:
	if not Game.started:
		return
	_dial.texture = UI.tex(UI.dial_name(Game.hour, Weather.kind))
	var wname := str(Weather.kind_def().get("name", Weather.kind.capitalize()))
	_dial.tooltip_text = "%s, %s" % [Game.time_of_day(), wname]
	_day.text = "Day %d" % Game.day
	_clock.text = "%02d:%02d" % [Game.hour, Game.minute]
	_period.text = "%s  ·  %s" % [Game.time_of_day(), wname]
	_place.text = str(DB.map(Game.current_map).get("name", Game.current_map))
	if Game.current_room != "":
		_place.text += "  ·  " + Game.current_room
	_money.text = str(Game.money)
	_stamina.max_value = Game.max_stamina()
	_stamina.value = Game.stamina_now
	_stamina_l.text = "%d/%d" % [int(Game.stamina_now), int(Game.max_stamina())]
	_mana.max_value = maxf(Game.max_mana(), 1.0)
	_mana.value = Game.mana_now
	_mana_l.text = "%d/%d" % [int(Game.mana_now), int(Game.max_mana())] if Game.has_flag("learned_resonance") else "sealed"
	_quest.text = _current_objective()
	_quest_box.visible = _quest.text != ""


func _current_objective() -> String:
	for qid in Game.quests:
		if not Game.quest_active(qid):
			continue
		var def: Dictionary = DB.quests.get(qid, {})
		if def.get("main", false):
			var stages: Array = def.get("stages", [])
			return "%s: %s" % [def.get("title", qid), stages[Game.quest_stage(qid)].get("text", "")]
	return ""


## Hides the exploration widgets during dance / visual-novel scenes while
## keeping toast notifications visible.
func set_exploring(on: bool) -> void:
	for c in get_children():
		if c != _toasts:
			c.visible = on
	if on:
		_hover_box.visible = _hover.text != ""
		_quest_box.visible = _quest.text != ""


func set_hover(text: String) -> void:
	_hover.text = text
	_hover_box.visible = text != ""
	_hover_box.reset_size()


func _process(delta: float) -> void:
	if _hover_box.visible:
		_hover_box.position = get_local_mouse_position() + Vector2(18, 14)
	# The coin spins every few seconds.
	_coin_t += delta
	var cycle := fmod(_coin_t, 3.0)
	var f := int(cycle / 0.08)
	_coin.texture = UI.tex("coin_spin_%d" % f) if f < 6 else UI.tex("coin")


func toast(text: String) -> void:
	var p := UI.paper("panel_card", 6)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text, 15)
	p.add_child(l)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_toasts.add_child(p)
	while _toasts.get_child_count() > 6:
		_toasts.get_child(0).free()
	var tw := p.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)
