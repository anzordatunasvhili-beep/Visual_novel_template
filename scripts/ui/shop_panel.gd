extends "res://scripts/ui/panel_base.gd"
## Buy / sell window for a shop defined in data/shops.json: a header card
## (greeting, coins, sell) and the stock as a two-column grid of item cards.

const InventoryPanel = preload("res://scripts/ui/inventory_panel.gd")

var shop_id := ""
var shop: Dictionary = {}


func _init(id := "") -> void:
	shop_id = id
	shop = DB.shops.get(id, {})
	super(str(shop.get("name", "Shop")), Vector2(880, 580))


func build() -> void:
	var head := UI.paper("panel_card", 8)
	body.add_child(head)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	head.add_child(top)
	var greet := UI.label("“%s”" % str(shop.get("greeting", "Take a look.")), 15, UI.MUTED)
	greet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	greet.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	greet.autowrap_mode = TextServer.AUTOWRAP_WORD
	top.add_child(greet)
	top.add_child(UI.icon("coin", 24))
	var money := UI.label(str(Game.money), 18, UI.GOLD)
	money.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(money)
	if shop.get("buys", true):
		var sb := UI.button("Sell items", _open_sell)
		sb.icon = UI.tex("bag")
		top.add_child(sb)

	var list := scroll_list()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(grid)
	var stock: Dictionary = shop.get("stock", {})
	for id in stock:
		var cond = stock[id].get("if", null) if typeof(stock[id]) == TYPE_DICTIONARY else null
		if not Rules.check(cond):
			continue
		grid.add_child(_item_card(str(id)))


func _item_card(id: String) -> Control:
	var it: Dictionary = DB.item(id)
	var price := price_of(id)
	var afford := Game.money >= price
	var card := UI.paper("panel_card", 8)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var frame := UI.paper("panel_frame", 2)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.add_child(UI.item_icon(it, 52, not afford))
	row.add_child(frame)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	row.add_child(v)
	v.add_child(UI.label(str(it.get("name", id)), 17, UI.rarity_color(str(it.get("rarity", "common")))))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 4)
	v.add_child(chips)
	var cat := str(DB.cfg("item_categories", {}).get(str(it.get("category", "")), it.get("category", "")))
	if it.has("slot"):
		chips.add_child(UI.chip(str(DB.cfg("slot_names", {}).get(str(it["slot"]), it["slot"]))))
		if str(it.get("style", "")) != "":
			chips.add_child(UI.chip(str(it["style"]).capitalize()))
	else:
		chips.add_child(UI.chip(cat))
	var d := UI.label(str(it.get("description", "")), 13, UI.MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size.x = 250
	v.add_child(d)
	var fits: Array = it.get("fits", [])
	if not fits.is_empty():
		v.add_child(UI.label("Fits: " + ", ".join(fits), 13, UI.MUTED))
	var buy := HBoxContainer.new()
	buy.add_theme_constant_override("separation", 6)
	v.add_child(buy)
	var owned := Game.inventory.count(id)
	if owned > 0:
		buy.add_child(UI.chip("own %d" % owned))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy.add_child(sp)
	buy.add_child(UI.icon("coin_small", 16))
	var pl := UI.label(str(price), 17, UI.GOLD if afford else UI.BAD)
	pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy.add_child(pl)
	var b := UI.button("Buy", _buy.bind(id), not afford, "" if afford else "Not enough coins")
	b.custom_minimum_size.x = 70
	buy.add_child(b)
	return card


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
