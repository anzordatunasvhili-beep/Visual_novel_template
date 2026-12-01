extends "res://scripts/ui/panel_base.gd"
## Read-only information windows: "stats", "bonds" (relationships), "quests".

const CharacterPortrait = preload("res://scripts/ui/character_portrait.gd")

var kind := "stats"


func _init(p_kind := "stats") -> void:
	kind = p_kind
	var titles := {"stats": "Character Statistics", "bonds": "Bonds", "quests": "Quest Journal"}
	super(str(titles.get(kind, kind)), Vector2(860, 560))


func build() -> void:
	match kind:
		"stats":
			_build_stats()
		"bonds":
			_build_bonds()
		"quests":
			_build_quests()


const GROUP_ICONS := {"Physical": "potion_red", "Dance": "icon_star_badge", "Social": "icon_bonds", "Magic": "potion_blue"}
const GROUP_BANNERS := {"Physical": "orange", "Dance": "yellow", "Social": "cream", "Magic": "navy"}


func _build_stats() -> void:
	# Header strip: name, coins, stamina and magic.
	var head := UI.paper("panel_card", 8)
	body.add_child(head)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	head.add_child(top)
	top.add_child(UI.label(str(DB.cfg("player_name", "You")), 20, UI.ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(UI.icon("coin", 24))
	top.add_child(UI.label(str(Game.money), 17, UI.GOLD))
	for r in [["potion_green", UI.STAMINA, Game.stamina_now, Game.max_stamina()], ["potion_blue", UI.MANA, Game.mana_now, Game.max_mana()]]:
		var gap := Control.new()
		gap.custom_minimum_size.x = 8
		top.add_child(gap)
		top.add_child(UI.icon(r[0], 24))
		var b := UI.bar(r[1], r[2], r[3], 14)
		b.custom_minimum_size.x = 90
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(b)
		top.add_child(UI.label("%d/%d" % [int(r[2]), int(r[3])], 15))
	# Four group cards.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(grid)
	var groups: Dictionary = DB.cfg("stat_groups", {})
	for g in groups:
		var card := UI.paper("panel_card", 10)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		card.add_child(box)
		var hr := HBoxContainer.new()
		hr.add_theme_constant_override("separation", 6)
		box.add_child(hr)
		hr.add_child(UI.icon(str(GROUP_ICONS.get(g, "star")), 26))
		hr.add_child(UI.banner(str(g), str(GROUP_BANNERS.get(g, "cream")), 16))
		for s in groups[g]:
			box.add_child(_stat_row(str(s)))
	var note := UI.label("Stats rise through jobs, training, dancing and magic. Clothing and gear add bonuses.", 14, UI.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(note)


func _stat_row(sid: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := UI.label(DB.stat_name(sid), 16)
	l.custom_minimum_size.x = 128
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	# Level in a small navy badge.
	var badge := UI.paper("pill_navy", 2)
	badge.custom_minimum_size = Vector2(44, 0)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lv := UI.label(str(Game.stat_level(sid)), 16, UI.LIGHT)
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(lv)
	row.add_child(badge)
	var bonus := Game.equipment_bonus("player", sid)
	var bl := UI.label("+%d" % bonus if bonus > 0 else "", 15, UI.GOOD)
	bl.custom_minimum_size.x = 26
	bl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bl)
	var xp := int(Game.stats[sid]["xp"])
	var need := Game.xp_needed(Game.stat_level(sid))
	var b := UI.bar(Color("#e0a63a"), xp, need, 12)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = "%d / %d xp to the next level" % [xp, need]
	row.add_child(b)
	var xl := UI.label("%d/%d" % [xp, need], 13, UI.MUTED)
	xl.custom_minimum_size.x = 48
	xl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	xl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(xl)
	return row


func _build_bonds() -> void:
	var list := scroll_list()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(grid)
	var any := false
	for cid in DB.characters:
		if cid == "player" or not Game.char_state(cid).get("met", false):
			continue
		any = true
		grid.add_child(_bond_card(cid))
	if not any:
		list.add_child(_empty_note("icon_bonds", "You haven't met anyone yet.", "Talk to people around Willowmere to start a bond."))


func _bond_card(cid: String) -> Control:
	var def: Dictionary = DB.character(cid)
	var card := UI.paper("panel_card", 10)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	# Portrait token + name banner + race / title.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var tok := CharacterPortrait.new(cid, true)
	tok.custom_minimum_size = Vector2(64, 64)
	head.add_child(tok)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hv)
	var nb := UI.banner(str(def.get("name", cid)), "navy", 17)
	nb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hv.add_child(nb)
	var sub := str(def.get("race", ""))
	if def.has("title"):
		sub += "  ·  " + str(def.get("title", ""))
	hv.add_child(UI.label(sub, 14, UI.MUTED))
	var p := UI.label(str(def.get("personality", "")), 14, UI.TEXT)
	p.autowrap_mode = TextServer.AUTOWRAP_WORD
	p.custom_minimum_size.x = 330
	v.add_child(p)
	# Love and obedience meters.
	var lv := Game.love(cid)
	var ob := Game.obedience(cid)
	v.add_child(_meter("heart", "Love", lv, UI.LOVE, Game.tier_name(lv, "love")))
	v.add_child(_meter("star_silver", "Obedience", ob, UI.OBEDIENCE, Game.tier_name(ob, "obedience")))
	# Favourite dance, difficulty, known gifts.
	var dance: Dictionary = def.get("dance", {})
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	v.add_child(info)
	info.add_child(UI.icon("icon_star_badge", 18))
	info.add_child(UI.label(str(DB.style(str(dance.get("favorite_style", ""))).get("name", "?")), 14))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(sp)
	info.add_child(UI.label("Difficulty: %s" % def.get("difficulty", "Normal"), 14, UI.MUTED))
	if lv >= 20 and dance.has("favorite_clothing_style"):
		v.add_child(UI.label("Likes %s clothing" % str(dance["favorite_clothing_style"]), 14, UI.MUTED))
	var known: Dictionary = Game.char_state(cid).get("known_gifts", {})
	var good: Array = []
	for item_id in known:
		if str(known[item_id]) in ["loved", "liked"]:
			good.append(str(DB.item(str(item_id)).get("name", item_id)))
	if not good.is_empty():
		var g := UI.label("Good gifts: " + ", ".join(good), 14, UI.GOOD)
		g.autowrap_mode = TextServer.AUTOWRAP_WORD
		g.custom_minimum_size.x = 330
		v.add_child(g)
	return card


func _meter(icon_name: String, title: String, value: int, color: Color, tier: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(UI.icon(icon_name, 20))
	var l := UI.label(title, 15)
	l.custom_minimum_size.x = 82
	row.add_child(l)
	var b := UI.bar(color, value, 100, 12)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = "%d / 100" % value
	row.add_child(b)
	var t := UI.paper("pill_cream", 2)
	t.custom_minimum_size.x = 104
	var tl := UI.label("%d  %s" % [value, tier], 13)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_child(tl)
	row.add_child(t)
	return row


func _empty_note(icon_name: String, title: String, hint: String) -> Control:
	var c := CenterContainer.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size.y = 300
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	c.add_child(v)
	var ic := UI.icon(icon_name, 48)
	v.add_child(ic)
	var t := UI.label(title, 18)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var h := UI.label(hint, 14, UI.MUTED)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	return c


func _build_quests() -> void:
	var list := scroll_list()
	list.add_theme_constant_override("separation", 10)
	var active: Array = []
	var done: Array = []
	for qid in Game.quests:
		if Game.quest_done(qid):
			done.append(qid)
		else:
			active.append(qid)
	active.sort_custom(func(a, b): return int(DB.quests[a].get("main", false)) > int(DB.quests[b].get("main", false)))
	if active.is_empty() and done.is_empty():
		list.add_child(_empty_note("icon_quest", "No quests yet.", "People around town will ask for your help."))
	for qid in active:
		list.add_child(_quest_card(str(qid)))
	if not done.is_empty():
		var hb := CenterContainer.new()
		list.add_child(hb)
		hb.add_child(UI.banner("Completed", "cream", 15))
		var dc := UI.paper("panel_card", 8)
		list.add_child(dc)
		var dv := VBoxContainer.new()
		dv.add_theme_constant_override("separation", 4)
		dc.add_child(dv)
		for qid in done:
			var r := HBoxContainer.new()
			r.add_theme_constant_override("separation", 8)
			r.add_child(UI.icon("icon_check", 18))
			r.add_child(UI.label(str(DB.quests[qid].get("title", qid)), 15, UI.MUTED))
			dv.add_child(r)


func _quest_card(qid: String) -> Control:
	var def: Dictionary = DB.quests[qid]
	var stages: Array = def.get("stages", [])
	var main := bool(def.get("main", false))
	var card := UI.paper("panel_card", 10)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var tb := UI.banner(str(def.get("title", qid)), "orange" if main else "yellow", 17)
	tb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	head.add_child(tb)
	head.add_child(UI.label("Main story" if main else "Side quest", 14, UI.MUTED))
	var d := UI.label(str(def.get("description", "")), 14, UI.MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size.x = 740
	v.add_child(d)
	var cur_i := Game.quest_stage(qid)
	for i in range(0, mini(cur_i + 1, stages.size())):
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 8)
		v.add_child(r)
		var current := i == cur_i
		r.add_child(UI.icon("icon_quest" if current else "icon_check", 20))
		var l := UI.label(str(stages[i].get("text", "")), 16 if current else 14, UI.TEXT if current else UI.GOOD)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size.x = 700
		r.add_child(l)
	return card
