extends "res://scripts/ui/panel_base.gd"
## Inventory browser. Modes:
##   "view" - use / equip items
##   "gift" - pick an item to give to `target` (emits item_chosen)
##   "sell" - sell items to the open shop (sell_rate of value)

signal item_chosen(item_id: String)

var mode := "view"
var target := ""
var sell_rate := 0.5
var category := ""
var selected := ""

const CATEGORY_ORDER := ["", "clothing", "dance_gear", "gear", "food", "consumable", "gift", "magic", "material", "quest"]


func _init(p_mode := "view", p_target := "") -> void:
	mode = p_mode
	target = p_target
	var t := "Inventory"
	if mode == "gift":
		t = "Give a gift to %s" % DB.char_name(target)
	elif mode == "sell":
		t = "Sell items"
	super(t, Vector2(960, 590))


func build() -> void:
	# Category tabs.
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 4)
	tabs.add_theme_constant_override("v_separation", 4)
	body.add_child(tabs)
	var names: Dictionary = DB.cfg("item_categories", {})
	for c in CATEGORY_ORDER:
		var b := UI.button("All" if c == "" else str(names.get(c, c.capitalize())), _set_category.bind(c))
		b.toggle_mode = true
		b.button_pressed = c == category
		b.add_theme_font_size_override("font_size", 14)
		tabs.add_child(b)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	body.add_child(split)

	# Left: item slots in a grid.
	var left := UI.paper("panel_card", 8)
	left.custom_minimum_size = Vector2(430, 0)
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(sc)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	sc.add_child(grid)

	var ids := Game.inventory.list(category)
	if mode == "gift":
		ids = ids.filter(func(i): return str(DB.item(i).get("category", "")) != "quest" or str(DB.item(i).get("deliver_to", "")) == target)
	if selected != "" and not Game.inventory.has(selected):
		selected = ""
	if selected == "" and not ids.is_empty():
		selected = str(ids[0])
	for id in ids:
		grid.add_child(_slot(str(id)))
	for k in range(ids.size(), maxi(20, ids.size())):
		grid.add_child(_empty_slot())

	# Right: the selected item.
	var detail := UI.paper("panel_card", 10)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(detail)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	detail.add_child(dv)
	_build_detail(dv)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	body.add_child(foot)
	foot.add_child(UI.icon("coin", 22))
	foot.add_child(UI.label(str(Game.money), 17, UI.GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	foot.add_child(UI.label("%d kinds of item" % Game.inventory.list("").size(), 14, UI.MUTED))


const SLOT := 74.0


func _slot(id: String) -> Control:
	var it: Dictionary = DB.item(id)
	var b := Button.new()
	b.theme_type_variation = "ListButton"
	b.custom_minimum_size = Vector2(SLOT, SLOT)
	b.toggle_mode = true
	b.button_pressed = id == selected
	b.tooltip_text = str(it.get("name", id))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(_select.bind(id))
	var ic := UI.item_icon(it, SLOT - 16, false)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ic.offset_left = 8
	ic.offset_top = 6
	ic.offset_right = -8
	ic.offset_bottom = -10
	b.add_child(ic)
	var n := Game.inventory.count(id)
	if n > 1:
		var badge := UI.chip("x%d" % n, "pill_navy", UI.LIGHT, 12)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		badge.offset_left = -38
		badge.offset_top = -27
		badge.offset_right = -6
		badge.offset_bottom = -5
		badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		badge.grow_vertical = Control.GROW_DIRECTION_BEGIN
		b.add_child(badge)
	return b


func _empty_slot() -> Control:
	var e := UI.paper("btn_cream", 0)
	e.custom_minimum_size = Vector2(SLOT, SLOT)
	e.modulate = Color(1, 1, 1, 0.45)
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return e


func _build_detail(box: VBoxContainer) -> void:
	if selected == "":
		var c := CenterContainer.new()
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(c)
		var v := VBoxContainer.new()
		c.add_child(v)
		v.add_child(UI.icon("bag", 48))
		var l := UI.label("Nothing here yet." if Game.inventory.list(category).is_empty() else "Select an item.", 16, UI.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		return
	var it: Dictionary = DB.item(selected)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	var frame := UI.paper("panel_frame", 4)
	frame.add_child(UI.item_icon(it, 80))
	head.add_child(frame)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hv)
	var nl := UI.label(str(it.get("name", selected)), 21, UI.rarity_color(str(it.get("rarity", "common"))))
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD
	nl.custom_minimum_size.x = 230
	hv.add_child(nl)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 4)
	hv.add_child(chips)
	chips.add_child(UI.chip(str(DB.cfg("item_categories", {}).get(str(it.get("category", "")), it.get("category", "")))))
	chips.add_child(UI.chip(str(it.get("rarity", "common")).capitalize(), "pill_cream", UI.rarity_color(str(it.get("rarity", "common")))))
	chips.add_child(UI.chip("x%d" % Game.inventory.count(selected)))
	var val := HBoxContainer.new()
	val.add_theme_constant_override("separation", 4)
	hv.add_child(val)
	val.add_child(UI.icon("coin_small", 14))
	val.add_child(UI.label("worth %d" % int(it.get("value", 0)), 14, UI.GOLD))
	var desc := UI.label(str(it.get("description", "")), 15)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	desc.custom_minimum_size.x = 330
	box.add_child(desc)
	if it.has("slot"):
		var sc := HFlowContainer.new()
		sc.add_theme_constant_override("h_separation", 4)
		sc.add_theme_constant_override("v_separation", 4)
		box.add_child(sc)
		sc.add_child(UI.chip(str(DB.cfg("slot_names", {}).get(str(it["slot"]), it["slot"])), "pill_navy", UI.LIGHT))
		if str(it.get("style", "")) != "":
			sc.add_child(UI.chip(str(it["style"]).capitalize()))
		for st in it.get("dance_compat", []):
			sc.add_child(UI.chip(str(DB.style(str(st)).get("name", st))))
		var fits: Array = it.get("fits", [])
		if not fits.is_empty():
			box.add_child(UI.label("Fits: " + ", ".join(fits), 14, UI.MUTED))
	var bonuses: Dictionary = it.get("bonuses", {})
	if not bonuses.is_empty():
		var bc := HFlowContainer.new()
		bc.add_theme_constant_override("h_separation", 4)
		bc.add_theme_constant_override("v_separation", 4)
		box.add_child(bc)
		for k in bonuses:
			var nm := DB.stat_name(str(k)) if k in Game.STAT_IDS else str(k).capitalize().replace("_", " ")
			bc.add_child(UI.chip("+%d %s" % [int(bonuses[k]), nm], "pill_cream", UI.GOOD))
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(sp)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 6)
	box.add_child(actions)
	match mode:
		"gift":
			actions.add_child(UI.button("Give", func(): item_chosen.emit(selected)))
		"sell":
			var price := int(int(it.get("value", 0)) * sell_rate)
			var can_sell := str(it.get("category", "")) != "quest" and price > 0
			var sb := UI.button("Sell for %d" % price, _sell, not can_sell)
			sb.icon = UI.tex("coin_small")
			actions.add_child(sb)
		_:
			if it.has("use"):
				actions.add_child(UI.button(str(it.get("use_label", "Use")), _use))
			if it.has("slot"):
				var reason := Game.equip_check("player", selected)
				actions.add_child(UI.button("Wear", _wear, reason != "", reason))


func _set_category(c: String) -> void:
	category = c
	rebuild()


func _select(id: String) -> void:
	selected = id
	rebuild()


func _use() -> void:
	var it: Dictionary = DB.item(selected)
	var cond = it.get("use_if", null)
	if not Rules.check(cond):
		Events.notify.emit(Rules.explain(cond))
		return
	if it.get("consumed", true):
		Game.inventory.remove(selected)
	Rules.apply(it.get("use", {}))
	Events.notify.emit(str(it.get("use_text", "Used %s." % it.get("name", selected))))
	rebuild()


func _wear() -> void:
	var r := Game.equip("player", selected)
	if r != "":
		Events.notify.emit(r)
	rebuild()


func _sell() -> void:
	var it: Dictionary = DB.item(selected)
	var price := int(int(it.get("value", 0)) * sell_rate)
	if Game.inventory.remove(selected):
		Game.add_money(price)
		Events.notify.emit("Sold %s for %d coins." % [it.get("name", selected), price])
	rebuild()
