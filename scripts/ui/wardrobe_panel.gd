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
	super("Wardrobe — %s" % DB.char_name(id) if id != "player" else "Wardrobe", Vector2(900, 580))


func build() -> void:
	var presets: Array = DB.cfg("outfit_presets", [])
	if preset_name == "" and not presets.is_empty():
		preset_name = str(presets[0])
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	body.add_child(row)

	var left := VBoxContainer.new()
	row.add_child(left)
	var portrait := CharacterPortrait.new(char_id)
	portrait.custom_minimum_size = Vector2(240, 400)
	left.add_child(portrait)
	var model: Dictionary = Game.model_of(char_id)
	left.add_child(UI.label("%s · %s" % [DB.char_name(char_id) if char_id != "player" else str(DB.cfg("player_name", "You")), model.get("race", "")], 15, UI.MUTED))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	var slot_names: Dictionary = DB.cfg("slot_names", {})
	for slot in Game.slots_of(char_id):
		var line := HBoxContainer.new()
		right.add_child(line)
		var l := UI.label(str(slot_names.get(slot, str(slot).capitalize())), 15)
		l.custom_minimum_size.x = 140
		line.add_child(l)
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.fit_to_longest_item = false
		line.add_child(ob)
		var choices: Array = [{"id": "", "src": "", "label": "(nothing)"}]
		var current := str(Game.equipped(char_id).get(slot, ""))
		if current != "":
			choices.append({"id": current, "src": char_id, "label": _item_label(current) + "  [worn]"})
		for src in _sources():
			var inv = Game.char_state(src)["inventory"]
			for id in inv.list(""):
				if str(DB.item(id).get("slot", "")) != slot:
					continue
				if Game.equip_check(char_id, id) != "":
					continue
				var suffix := "" if src == char_id else "  (yours — will be given)"
				choices.append({"id": id, "src": src, "label": _item_label(id) + suffix})
		var sel := 0
		for i in choices.size():
			var c: Dictionary = choices[i]
			ob.add_item(str(c["label"]), i)
			if str(c["id"]) != "":
				ob.set_item_icon(i, Assets.icon(str(DB.item(str(c["id"])).get("icon", ""))))
			if str(c["id"]) == current and str(c["src"]) == char_id:
				sel = i
		ob.select(sel)
		ob.item_selected.connect(_on_choice.bind(slot, choices))

	right.add_child(HSeparator.new())
	right.add_child(UI.label(_style_summary(), 14, UI.MUTED))
	right.add_child(HSeparator.new())
	var pr := HBoxContainer.new()
	right.add_child(pr)
	pr.add_child(UI.label("Preset:", 15))
	var pob := OptionButton.new()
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


func _style_summary() -> String:
	var counts := {}
	var dance := {}
	for slot in Game.equipped(char_id):
		var it: Dictionary = DB.item(str(Game.equipped(char_id)[slot]))
		var s := str(it.get("style", ""))
		if s != "":
			counts[s] = int(counts.get(s, 0)) + 1
		for d in it.get("dance_compat", []):
			dance[d] = int(dance.get(d, 0)) + 1
	var parts: Array = []
	for s in counts:
		parts.append("%s ×%d" % [str(s).capitalize(), counts[s]])
	var dparts: Array = []
	for d in dance:
		dparts.append("%s +%d%%" % [DB.style(str(d)).get("name", d), int(dance[d]) * 5])
	var out := "Styles worn: " + (", ".join(parts) if not parts.is_empty() else "none")
	out += "\nDance outfit bonus: " + (", ".join(dparts) if not dparts.is_empty() else "none")
	var fav := str(DB.character(char_id).get("dance", {}).get("favorite_clothing_style", ""))
	if char_id != "player" and fav != "" and Game.love(char_id) >= 20:
		out += "\n%s seems to prefer %s clothing." % [DB.char_name(char_id), fav]
	return out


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
