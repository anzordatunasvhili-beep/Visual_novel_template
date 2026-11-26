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
	super(t, Vector2(820, 520))


func build() -> void:
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	var names: Dictionary = DB.cfg("item_categories", {})
	for c in CATEGORY_ORDER:
		var b := UI.button("All" if c == "" else str(names.get(c, c.capitalize())), _set_category.bind(c))
		b.toggle_mode = true
		b.button_pressed = c == category
		tabs.add_child(b)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	body.add_child(split)

	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(400, 0)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)

	var ids := Game.inventory.list(category)
	if mode == "gift":
		ids = ids.filter(func(i): return str(DB.item(i).get("category", "")) != "quest" or str(DB.item(i).get("deliver_to", "")) == target)
	if ids.is_empty():
		list.add_child(UI.label("Nothing here.", 15, UI.MUTED))
	if selected != "" and not Game.inventory.has(selected):
		selected = ""
	for id in ids:
		var it: Dictionary = DB.item(id)
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon = Assets.icon(str(it.get("icon", "")))
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 28)
		b.text = "%s  x%d" % [it.get("name", id), Game.inventory.count(id)]
		b.add_theme_color_override("font_color", UI.rarity_color(str(it.get("rarity", "common"))))
		b.toggle_mode = true
		b.button_pressed = id == selected
		b.pressed.connect(_select.bind(id))
		list.add_child(b)

	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(detail)
	_build_detail(detail)
	body.add_child(UI.label("Coins: %d" % Game.money, 15, Color("#ffd36b")))


func _build_detail(box: VBoxContainer) -> void:
	if selected == "":
		box.add_child(UI.label("Select an item.", 15, UI.MUTED))
		return
	var it: Dictionary = DB.item(selected)
	var head := HBoxContainer.new()
	box.add_child(head)
	var icon := TextureRect.new()
	icon.texture = Assets.icon(str(it.get("icon", "")))
	icon.custom_minimum_size = Vector2(72, 72)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(icon)
	var hv := VBoxContainer.new()
	head.add_child(hv)
	hv.add_child(UI.label(str(it.get("name", selected)), 20, UI.rarity_color(str(it.get("rarity", "common")))))
	var cat_name := str(DB.cfg("item_categories", {}).get(str(it.get("category", "")), it.get("category", "")))
	hv.add_child(UI.label("%s · %s · value %d" % [cat_name, str(it.get("rarity", "common")).capitalize(), int(it.get("value", 0))], 13, UI.MUTED))
	var desc := UI.label(str(it.get("description", "")), 15)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	desc.custom_minimum_size.x = 340
	box.add_child(desc)
	if it.has("slot"):
		var info := "Slot: %s   Style: %s" % [DB.cfg("slot_names", {}).get(str(it["slot"]), it["slot"]), str(it.get("style", "-")).capitalize()]
		var compat: Array = it.get("dance_compat", [])
		if not compat.is_empty():
			info += "\nGood for: " + ", ".join(compat.map(func(s): return str(DB.style(str(s)).get("name", s))))
		var fits: Array = it.get("fits", [])
		if not fits.is_empty():
			info += "\nFits: " + ", ".join(fits)
		var l := UI.label(info, 14, UI.MUTED)
		box.add_child(l)
	var bonuses: Dictionary = it.get("bonuses", {})
	if not bonuses.is_empty():
		var parts: Array = []
		for k in bonuses:
			parts.append("+%d %s" % [int(bonuses[k]), DB.stat_name(str(k)) if k in Game.STAT_IDS else str(k).capitalize().replace("_", " ")])
		box.add_child(UI.label("Bonuses: " + ", ".join(parts), 14, UI.STAMINA))
	var actions := HBoxContainer.new()
	box.add_child(actions)
	match mode:
		"gift":
			actions.add_child(UI.button("Give", func(): item_chosen.emit(selected)))
		"sell":
			var price := int(int(it.get("value", 0)) * sell_rate)
			var can_sell := str(it.get("category", "")) != "quest" and price > 0
			actions.add_child(UI.button("Sell for %d" % price, _sell, not can_sell))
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
