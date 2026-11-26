extends "res://scripts/ui/panel_base.gd"
## Buy / sell window for a shop defined in data/shops.json.

const InventoryPanel = preload("res://scripts/ui/inventory_panel.gd")

var shop_id := ""
var shop: Dictionary = {}


func _init(id := "") -> void:
	shop_id = id
	shop = DB.shops.get(id, {})
	super(str(shop.get("name", "Shop")), Vector2(760, 540))


func build() -> void:
	var top := HBoxContainer.new()
	body.add_child(top)
	var greet := UI.label(str(shop.get("greeting", "Take a look.")), 15, UI.MUTED)
	greet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	greet.autowrap_mode = TextServer.AUTOWRAP_WORD
	top.add_child(greet)
	top.add_child(UI.label("%d coins" % Game.money, 16, Color("#ffd36b")))
	if shop.get("buys", true):
		top.add_child(UI.button("Sell items…", _open_sell))
	var list := scroll_list()
	var stock: Dictionary = shop.get("stock", {})
	for id in stock:
		var it: Dictionary = DB.item(id)
		var price := price_of(str(id))
		var cond = stock[id].get("if", null) if typeof(stock[id]) == TYPE_DICTIONARY else null
		if not Rules.check(cond):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		var icon := TextureRect.new()
		icon.texture = Assets.icon(str(it.get("icon", "")))
		icon.custom_minimum_size = Vector2(40, 40)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(icon)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UI.label(str(it.get("name", id)), 16, UI.rarity_color(str(it.get("rarity", "common")))))
		var sub := str(it.get("description", ""))
		if it.has("slot"):
			sub = "%s · %s — %s" % [DB.cfg("slot_names", {}).get(str(it["slot"]), it["slot"]), str(it.get("style", "")).capitalize(), sub]
			var fits: Array = it.get("fits", [])
			if not fits.is_empty():
				sub += " (fits: %s)" % ", ".join(fits)
		var d := UI.label(sub, 13, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD
		d.custom_minimum_size.x = 420
		v.add_child(d)
		var owned := Game.inventory.count(str(id))
		if owned > 0:
			row.add_child(UI.label("own %d" % owned, 13, UI.MUTED))
		row.add_child(UI.button("Buy %d" % price, _buy.bind(str(id)), Game.money < price))


func price_of(id: String) -> int:
	var entry = shop.get("stock", {}).get(id, 0)
	if typeof(entry) == TYPE_DICTIONARY:
		return int(entry.get("price", DB.item(id).get("value", 0)))
	if int(entry) > 0:
		return int(entry)
	return int(DB.item(id).get("value", 0))


func _buy(id: String) -> void:
	var price := price_of(id)
	if not Game.add_money(-price):
		Events.notify.emit("Not enough coins.")
		return
	if Game.inventory.add(id) == 0:
		Game.add_money(price)
		Events.notify.emit("You can't carry more of that.")
		return
	Events.notify.emit("Bought %s." % DB.item(id).get("name", id))


func _open_sell() -> void:
	var p := InventoryPanel.new("sell")
	p.sell_rate = float(shop.get("sell_rate", 0.5))
	get_parent().add_child(p)
