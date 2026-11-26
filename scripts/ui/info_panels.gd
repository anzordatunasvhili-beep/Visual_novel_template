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


func _build_stats() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 24)
	body.add_child(top)
	top.add_child(UI.label("%s — %d coins" % [DB.cfg("player_name", "You"), Game.money], 17, UI.ACCENT))
	top.add_child(UI.label("Stamina %d/%d" % [int(Game.stamina_now), int(Game.max_stamina())], 15, UI.STAMINA))
	top.add_child(UI.label("Magic %d/%d" % [int(Game.mana_now), int(Game.max_mana())], 15, UI.MANA))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 10)
	body.add_child(grid)
	var groups: Dictionary = DB.cfg("stat_groups", {})
	for g in groups:
		var box := VBoxContainer.new()
		box.custom_minimum_size.x = 380
		grid.add_child(box)
		box.add_child(UI.label(str(g), 18, UI.ACCENT))
		for s in groups[g]:
			var sid := str(s)
			var row := HBoxContainer.new()
			box.add_child(row)
			var l := UI.label(DB.stat_name(sid), 15)
			l.custom_minimum_size.x = 130
			row.add_child(l)
			var bonus := Game.equipment_bonus("player", sid)
			row.add_child(UI.label("%d%s" % [Game.stat_level(sid), " (+%d)" % bonus if bonus > 0 else ""], 15, Color.WHITE))
			var xp := int(Game.stats[sid]["xp"])
			var need := Game.xp_needed(Game.stat_level(sid))
			var b := UI.bar(UI.ACCENT, xp, need, 8)
			b.custom_minimum_size.x = 140
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.tooltip_text = "%d / %d xp" % [xp, need]
			row.add_child(b)
	var note := UI.label("Stats rise through jobs, training, dancing and magic. Clothing and gear add bonuses.", 13, UI.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	body.add_child(note)


func _build_bonds() -> void:
	var list := scroll_list()
	var any := false
	for cid in DB.characters:
		if cid == "player" or not Game.char_state(cid).get("met", false):
			continue
		any = true
		var def: Dictionary = DB.character(cid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		list.add_child(row)
		var tok := CharacterPortrait.new(cid, true)
		tok.custom_minimum_size = Vector2(56, 56)
		row.add_child(tok)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UI.label("%s — %s %s" % [def.get("name", cid), def.get("race", ""), ("· " + str(def.get("title", ""))) if def.has("title") else ""], 17, UI.ACCENT))
		var p := UI.label(str(def.get("personality", "")), 13, UI.MUTED)
		p.autowrap_mode = TextServer.AUTOWRAP_WORD
		p.custom_minimum_size.x = 560
		v.add_child(p)
		var bars := HBoxContainer.new()
		v.add_child(bars)
		var lv := Game.love(cid)
		var ob := Game.obedience(cid)
		bars.add_child(UI.label("Love %d" % lv, 14, UI.LOVE))
		var lb := UI.bar(UI.LOVE, lv, 100, 10)
		lb.custom_minimum_size.x = 120
		lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bars.add_child(lb)
		bars.add_child(UI.label(Game.tier_name(lv, "love"), 13, UI.MUTED))
		bars.add_child(UI.label("   Obedience %d" % ob, 14, UI.OBEDIENCE))
		var obb := UI.bar(UI.OBEDIENCE, ob, 100, 10)
		obb.custom_minimum_size.x = 120
		obb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bars.add_child(obb)
		bars.add_child(UI.label(Game.tier_name(ob, "obedience"), 13, UI.MUTED))
		var dance: Dictionary = def.get("dance", {})
		var extra := "Favourite dance: %s" % DB.style(str(dance.get("favorite_style", ""))).get("name", "?")
		if lv >= 20 and dance.has("favorite_clothing_style"):
			extra += "   ·   Likes %s clothing" % str(dance["favorite_clothing_style"])
		var known: Dictionary = Game.char_state(cid).get("known_gifts", {})
		var loved: Array = []
		for item_id in known:
			if str(known[item_id]) in ["loved", "liked"]:
				loved.append(str(DB.item(str(item_id)).get("name", item_id)))
		if not loved.is_empty():
			extra += "\nKnown good gifts: " + ", ".join(loved)
		extra += "   ·   Difficulty: %s" % def.get("difficulty", "Normal")
		v.add_child(UI.label(extra, 13))
		list.add_child(HSeparator.new())
	if not any:
		list.add_child(UI.label("You haven't met anyone yet.", 15, UI.MUTED))


func _build_quests() -> void:
	var list := scroll_list()
	var active: Array = []
	var done: Array = []
	for qid in Game.quests:
		if Game.quest_done(qid):
			done.append(qid)
		else:
			active.append(qid)
	active.sort_custom(func(a, b): return int(DB.quests[a].get("main", false)) > int(DB.quests[b].get("main", false)))
	if active.is_empty():
		list.add_child(UI.label("No active quests.", 15, UI.MUTED))
	for qid in active:
		var def: Dictionary = DB.quests[qid]
		var stages: Array = def.get("stages", [])
		list.add_child(UI.label(("◆ " if def.get("main", false) else "◇ ") + str(def.get("title", qid)), 18, UI.ACCENT))
		var d := UI.label(str(def.get("description", "")), 13, UI.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD
		d.custom_minimum_size.x = 780
		list.add_child(d)
		for i in Game.quest_stage(qid):
			list.add_child(UI.label("   ✓ " + str(stages[i].get("text", "")), 14, Color("#8fae7a")))
		var cur := UI.label("   ➜ " + str(stages[Game.quest_stage(qid)].get("text", "")), 15)
		cur.autowrap_mode = TextServer.AUTOWRAP_WORD
		cur.custom_minimum_size.x = 780
		list.add_child(cur)
		list.add_child(HSeparator.new())
	if not done.is_empty():
		list.add_child(UI.label("Completed", 16, UI.MUTED))
		for qid in done:
			list.add_child(UI.label("   ✓ " + str(DB.quests[qid].get("title", qid)), 14, Color("#8fae7a")))
