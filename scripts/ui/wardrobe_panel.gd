extends "res://scripts/ui/panel_base.gd"
## Layered clothing editor for any character. Each body slot of the character's
## model gets a dropdown of compatible items. When dressing someone else, the
## player's own clothes are offered too (and are handed over when chosen).
## Outfit presets (Everyday, Formal Dance, ...) can be saved and applied.

const CharacterPortrait = preload("res://scripts/ui/character_portrait.gd")

var char_id := "player"
var preset_name := ""


func _init(id := "player") -> void:
	char_id = id
	super("Wardrobe — %s" % DB.char_name(id) if id != "player" else "Wardrobe", Vector2(980, 600))


var sel_slot := ""


func build() -> void:
	var presets: Array = DB.cfg("outfit_presets", [])
	if preset_name == "" and not presets.is_empty():
		preset_name = str(presets[0])
	var slots: Array = Game.slots_of(char_id)
	if sel_slot == "" or not sel_slot in slots:
		sel_slot = str(slots[0]) if not slots.is_empty() else ""
		for sl in slots:
			var worn := 1 if str(Game.equipped(char_id).get(str(sl), "")) != "" else 0
			if _choices(str(sl)).size() > 1 + worn:      # something new to put on
				sel_slot = str(sl)
				break
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	# --- left: portrait card -------------------------------------------------------
	var left := UI.paper("panel_card", 8)
	left.custom_minimum_size.x = 230
	row.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var portrait := CharacterPortrait.new(char_id)
	portrait.custom_minimum_size = Vector2(210, 300)
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(portrait)
	var nm := DB.char_name(char_id) if char_id != "player" else str(DB.cfg("player_name", "You"))
	var nb := CenterContainer.new()
	lv.add_child(nb)
	nb.add_child(UI.banner(nm, "navy", 17))
	var model: Dictionary = Game.model_of(char_id)
	var rc := CenterContainer.new()
	lv.add_child(rc)
	rc.add_child(UI.chip(str(model.get("race", "")).capitalize()))

	# --- middle: slots ---------------------------------------------------------------
	var mid := UI.paper("panel_card", 8)
	mid.custom_minimum_size.x = 290
	mid.size_flags_horizontal = Control.SIZE_FILL
	mid.clip_contents = true
	row.add_child(mid)
	var ms := ScrollContainer.new()
	ms.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ms.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(ms)
	var mv := VBoxContainer.new()
	mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mv.add_theme_constant_override("separation", 4)
	ms.add_child(mv)
	for slot in slots:
		mv.add_child(_slot_button(str(slot)))

	# --- right: picker for the selected slot --------------------------------------------
	var right := UI.paper("panel_card", 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.clip_contents = true
	row.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	_build_picker(rv)

	# --- bottom: style summary + presets ---------------------------------------------------
	var foot := UI.paper("panel_card", 6)
	body.add_child(foot)
	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 6)
	foot.add_child(fv)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 4)
	fv.add_child(chips)
	_summary_chips(chips)
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 6)
	fv.add_child(pr)
	pr.add_child(UI.icon("chest", 22))
	pr.add_child(UI.label("Outfit preset", 15))
	var pob := OptionButton.new()
	pob.custom_minimum_size.x = 200
	var names: Array = presets.duplicate()
	for n in Game.char_state(char_id)["presets"]:
		if not n in names:
			names.append(n)
	for i in names.size():
		var has: bool = Game.char_state(char_id)["presets"].has(names[i])
		pob.add_item(str(names[i]) + ("" if has else "  (empty)"), i)
		if str(names[i]) == preset_name:
			pob.select(i)
	pob.item_selected.connect(func(i: int):
		preset_name = str(names[i])
	)
	pr.add_child(pob)
	pr.add_child(UI.button("Apply", _apply_preset))
	pr.add_child(UI.button("Save current", _save_preset))


## Long names end in "..." instead of widening the window.
func _ellipsis(l: Label) -> void:
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 1


func _slot_button(slot: String) -> Control:
	var slot_names: Dictionary = DB.cfg("slot_names", {})
	var current := str(Game.equipped(char_id).get(slot, ""))
	var b := Button.new()
	b.theme_type_variation = "ListButton"
	b.toggle_mode = true
	b.button_pressed = slot == sel_slot
	b.custom_minimum_size = Vector2(0, 48)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func():
		sel_slot = slot
		rebuild())
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -8
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	if current != "":
		var ic := UI.item_icon(DB.item(current), 34)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(ic)
	else:
		var e := UI.paper("btn_cream", 0)
		e.custom_minimum_size = Vector2(34, 34)
		e.modulate = Color(1, 1, 1, 0.5)
		e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		e.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(e)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var on := slot == sel_slot
	var sl := UI.label(str(slot_names.get(slot, slot.capitalize())), 13, UI.LIGHT if on else UI.MUTED)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ellipsis(sl)
	v.add_child(sl)
	var it_name := str(DB.item(current).get("name", current)) if current != "" else "— nothing —"
	var il := UI.label(it_name, 16, UI.LIGHT if on else (UI.rarity_color(str(DB.item(current).get("rarity", "common"))) if current != "" else UI.MUTED))
	il.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ellipsis(il)
	v.add_child(il)
	return b


func _build_picker(box: VBoxContainer) -> void:
	var slot_names: Dictionary = DB.cfg("slot_names", {})
	var hb := CenterContainer.new()
	box.add_child(hb)
	hb.add_child(UI.banner(str(slot_names.get(sel_slot, sel_slot.capitalize())), "cream", 16))
	var choices := _choices(sel_slot)
	var current := str(Game.equipped(char_id).get(sel_slot, ""))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	sc.add_child(list)
	if choices.size() <= 1:
		var e := UI.label("Nothing to wear here yet.\nBuy clothes at Celine's Boutique.", 14, UI.MUTED)
		e.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(e)
	for i in choices.size():
		var c: Dictionary = choices[i]
		var id := str(c["id"])
		if id == "":
			continue
		var worn := id == current and str(c["src"]) == char_id
		var b := Button.new()
		b.theme_type_variation = "ListButton"
		b.toggle_mode = true
		b.button_pressed = worn
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon = Assets.icon(str(DB.item(id).get("icon", "")))
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 34)
		var it: Dictionary = DB.item(id)
		var txt := str(it.get("name", id))
		if str(it.get("style", "")) != "":
			txt += "  ·  " + str(it["style"]).capitalize()
		if worn:
			txt += "  (worn)"
		elif str(c["src"]) != char_id:
			txt += "  (yours, will be given)"
		b.text = txt
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.clip_text = true
		b.tooltip_text = "%s
%s" % [txt, str(it.get("description", ""))]
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(_on_choice.bind(i, sel_slot, choices))
		list.add_child(b)
	if current != "":
		var off := UI.button("Take off", _on_choice.bind(0, sel_slot, choices))
		off.icon = UI.tex("icon_cross")
		box.add_child(off)


func _choices(slot: String) -> Array:
	var choices: Array = [{"id": "", "src": "", "label": "(nothing)"}]
	var current := str(Game.equipped(char_id).get(slot, ""))
	if current != "":
		choices.append({"id": current, "src": char_id, "label": _item_label(current)})
	for src in _sources():
		var inv = Game.char_state(src)["inventory"]
		for id in inv.list(""):
			if str(DB.item(id).get("slot", "")) != slot:
				continue
			if Game.equip_check(char_id, id) != "":
				continue
			choices.append({"id": id, "src": src, "label": _item_label(id)})
	return choices


func _summary_chips(box: Control) -> void:
	var counts := {}
	var dance := {}
	for slot in Game.equipped(char_id):
		var it: Dictionary = DB.item(str(Game.equipped(char_id)[slot]))
		var s := str(it.get("style", ""))
		if s != "":
			counts[s] = int(counts.get(s, 0)) + 1
		for d in it.get("dance_compat", []):
			dance[d] = int(dance.get(d, 0)) + 1
	box.add_child(UI.label("Styles", 14, UI.MUTED))
	if counts.is_empty():
		box.add_child(UI.chip("none"))
	for s in counts:
		box.add_child(UI.chip("%s x%d" % [str(s).capitalize(), counts[s]], "pill_navy", UI.LIGHT))
	var gap := Control.new()
	gap.custom_minimum_size.x = 12
	box.add_child(gap)
	box.add_child(UI.label("Dance bonus", 14, UI.MUTED))
	if dance.is_empty():
		box.add_child(UI.chip("none"))
	for d in dance:
		box.add_child(UI.chip("%s +%d%%" % [DB.style(str(d)).get("name", d), int(dance[d]) * 5], "pill_cream", UI.GOOD))
	var fav := str(DB.character(char_id).get("dance", {}).get("favorite_clothing_style", ""))
	if char_id != "player" and fav != "" and Game.love(char_id) >= 20:
		box.add_child(UI.chip("Prefers %s" % fav, "pill_cream", UI.LOVE))


func _sources() -> Array:
	return [char_id] if char_id == "player" else [char_id, "player"]


func _item_label(id: String) -> String:
	var it: Dictionary = DB.item(id)
	return "%s  · %s" % [it.get("name", id), str(it.get("style", "")).capitalize()]


func _on_choice(index: int, slot: String, choices: Array) -> void:
	var c: Dictionary = choices[index]
	var id := str(c["id"])
	if id == "":
		Game.unequip(char_id, slot)
	elif id == str(Game.equipped(char_id).get(slot, "")) and str(c["src"]) == char_id:
		return
	else:
		var r := Game.equip(char_id, id, str(c["src"]))
		if r != "":
			Events.notify.emit(r)
		elif char_id != "player":
			_react_to_clothing(id)
	rebuild()


## NPCs react to being dressed in their favourite style.
func _react_to_clothing(item_id: String) -> void:
	var fav := str(DB.character(char_id).get("dance", {}).get("favorite_clothing_style", ""))
	if fav != "" and str(DB.item(item_id).get("style", "")) == fav:
		var d := Game.change_love(char_id, 1, true)
		if d > 0:
			Events.notify.emit("%s likes this look. (Love +%d)" % [DB.char_name(char_id), d])


func _apply_preset() -> void:
	if not Game.char_state(char_id)["presets"].has(preset_name):
		Events.notify.emit("Preset '%s' is empty — save one first." % preset_name)
		return
	var missing := Game.apply_preset(char_id, preset_name)
	if not missing.is_empty():
		Events.notify.emit("Missing items: " + ", ".join(missing.map(func(i): return str(DB.item(str(i)).get("name", i)))))
	rebuild()


func _save_preset() -> void:
	Game.save_preset(char_id, preset_name)
	rebuild()
