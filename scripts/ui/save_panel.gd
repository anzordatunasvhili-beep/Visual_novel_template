extends "res://scripts/ui/panel_base.gd"
## Save / load screen: the quick-save slot plus Game.SLOT_COUNT manual slots,
## each a paper card with day, time, place, coins and when it was saved.
##   mode "save": write a slot (overwriting asks for a second click)
##   mode "load": emits load_requested(slot)

signal load_requested(slot: int)

var mode := "save"
var _confirm := -1


func _init(p_mode := "save") -> void:
	mode = p_mode
	super("Save Game" if mode == "save" else "Load Game", Vector2(760, 590))


func build() -> void:
	var list := scroll_list()
	list.add_theme_constant_override("separation", 8)
	for slot in range(0, Game.SLOT_COUNT + 1):
		list.add_child(_card(slot))


func _card(slot: int) -> Control:
	var info := Game.slot_info(slot)
	var card := UI.paper("panel_card", 8)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var badge := UI.paper("pill_navy" if slot > 0 else "pill_cream", 4)
	badge.custom_minimum_size = Vector2(78, 0)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bl := UI.label("Quick" if slot == 0 else "Slot %d" % slot, 15, UI.LIGHT if slot > 0 else UI.INK)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	row.add_child(badge)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	row.add_child(v)
	if info.is_empty():
		v.add_child(UI.label("Empty slot", 17, UI.MUTED))
		v.add_child(UI.label("F5 quick-saves here" if slot == 0 else "—", 13, UI.MUTED))
	elif info.get("corrupt", false):
		v.add_child(UI.label("Damaged save", 17, UI.BAD))
	else:
		var place := str(DB.map(str(info["map"])).get("name", info["map"]))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		v.add_child(h)
		h.add_child(UI.label("Day %d  %02d:%02d" % [info["day"], info["hour"], info["minute"]], 17))
		h.add_child(UI.icon("icon_pin", 18))
		h.add_child(UI.label(place, 17))
		var m := HBoxContainer.new()
		m.add_theme_constant_override("separation", 6)
		v.add_child(m)
		m.add_child(UI.icon("coin_small", 14))
		m.add_child(UI.label(str(info["money"]), 14, UI.GOLD))
		m.add_child(UI.label("·  saved %s" % str(info["saved_at"]).replace("T", " ").left(16), 14, UI.MUTED))
	var filled := not info.is_empty()
	if mode == "save":
		var label := "Save"
		if filled:
			label = "Overwrite?" if _confirm == slot else "Save here"
		var sb := UI.button(label, _save.bind(slot))
		sb.custom_minimum_size = Vector2(120, 40)
		sb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sb)
	else:
		var lb := UI.button("Load", func(): load_requested.emit(slot), not filled or info.get("corrupt", false))
		lb.custom_minimum_size = Vector2(100, 40)
		lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lb)
	if filled:
		var db := UI.icon_button("icon_cross", _delete.bind(slot), "Delete this save", 40)
		db.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(db)
	return card


func _save(slot: int) -> void:
	if Game.has_save(slot) and _confirm != slot:
		_confirm = slot
		rebuild()
		return
	_confirm = -1
	Game.save_game(slot)
	rebuild()


func _delete(slot: int) -> void:
	Game.delete_save(slot)
	_confirm = -1
	rebuild()
