extends Node
## Main controller. Owns the two visual modes:
##   A) isometric exploration (IsoWorld + HUD + menu panels)
##   B) full-screen scenes (visual-novel dialogue and dance scenes)
## Scenes are stacked on a separate canvas layer; while one is active the world
## is hidden and paused, so location, NPC positions, quests and relationships
## are preserved exactly when the player returns.

const World = preload("res://scripts/world/iso_world.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")
const HUD = preload("res://scripts/ui/hud.gd")
const VNScene = preload("res://scripts/scenes/vn_scene.gd")
const DanceScene = preload("res://scripts/scenes/dance_scene.gd")
const InventoryPanel = preload("res://scripts/ui/inventory_panel.gd")
const WardrobePanel = preload("res://scripts/ui/wardrobe_panel.gd")
const ShopPanel = preload("res://scripts/ui/shop_panel.gd")
const InfoPanels = preload("res://scripts/ui/info_panels.gd")
const ChoicePanel = preload("res://scripts/ui/choice_panel.gd")
const SavePanel = preload("res://scripts/ui/save_panel.gd")
const CharacterPortrait = preload("res://scripts/ui/character_portrait.gd")

var theme: Theme
var world: World
var ui_root: Control
var scene_root: Control
var hud: HUD
var fade: ColorRect
var title_screen: Control
var scene_stack: Array = []
var queue: Array = []
var _was_exploring := true
var weather_fx: ColorRect


func _ready() -> void:
	randomize()
	theme = UI.build()
	UI.apply_cursors()

	world = World.new()
	add_child(world)
	world.visible = false
	world.process_mode = Node.PROCESS_MODE_DISABLED

	# Weather overlay (rain, snow, leaves, lightning) between the world and the UI.
	var wl := CanvasLayer.new()
	wl.layer = 5
	add_child(wl)
	weather_fx = ColorRect.new()
	weather_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	weather_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wmat := ShaderMaterial.new()
	wmat.shader = preload("res://shaders/weather_fx.gdshader")
	weather_fx.material = wmat
	wl.add_child(weather_fx)
	ui_root = _layer_root(35)       # menus draw above the HUD
	UI.pixel(ui_root)
	scene_root = _layer_root(20)        # portraits stay smooth; scene UI sets its own filter
	var hud_root := _layer_root(30)
	UI.pixel(hud_root)
	hud = HUD.new()
	hud_root.add_child(hud)
	hud.visible = false
	var fade_root := _layer_root(40)
	fade = ColorRect.new()
	fade.color = Color.BLACK
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.modulate.a = 0.0
	fade_root.add_child(fade)

	Events.scene_requested.connect(func(id: String): play_scene(id))
	Events.dance_requested.connect(func(cfg: Dictionary): play_dance(cfg))
	Events.warp_requested.connect(_warp)
	world.interact_npc.connect(_on_npc)
	world.interact_object.connect(_on_object)
	world.hover_changed.connect(hud.set_hover)
	world.player_fainted.connect(_on_fainted)
	hud.menu_pressed.connect(_on_menu)
	_show_title()


func _layer_root(layer: int) -> Control:
	var cl := CanvasLayer.new()
	cl.layer = layer
	add_child(cl)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	cl.add_child(root)
	return root


# --- Mode management ------------------------------------------------------------------

func _process(_delta: float) -> void:
	var in_scene := not scene_stack.is_empty()
	var modal := ui_root.get_child_count() > 0
	var playing := Game.started and title_screen == null
	world.visible = playing and not in_scene
	weather_fx.visible = world.visible and not DB.map(Game.current_map).get("indoor", false)
	if weather_fx.visible:
		(weather_fx.material as ShaderMaterial).set_shader_parameter("cam", world.camera.position)
	var run_world := playing and not in_scene and not modal
	world.process_mode = Node.PROCESS_MODE_INHERIT if run_world else Node.PROCESS_MODE_DISABLED
	hud.visible = playing
	var exploring := playing and not in_scene
	if exploring != _was_exploring:
		_was_exploring = exploring
		hud.set_exploring(exploring)
	Game.clock_paused = not run_world


func _unhandled_input(event: InputEvent) -> void:
	if not Game.started or title_screen != null or not scene_stack.is_empty():
		return
	if ui_root.get_child_count() > 0:
		return
	var menus := {"open_inventory": "inventory", "open_wardrobe": "wardrobe", "open_stats": "stats",
		"open_bonds": "bonds", "open_quests": "quests", "quick_save": "quicksave", "quick_load": "load"}
	for action in menus:
		if event.is_action_pressed(action):
			_on_menu(menus[action])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_cancel"):
		_pause_menu()
		get_viewport().set_input_as_handled()


func open_panel(p: Control) -> Control:
	if ui_root == null:     # not in the scene tree (headless tests)
		p.queue_free()
		return p
	ui_root.add_child(p)
	return p


func _close_panels() -> void:
	for c in ui_root.get_children():
		c.queue_free()
		ui_root.remove_child(c)


func _on_menu(m: String) -> void:
	if not scene_stack.is_empty():
		return
	_close_panels()
	match m:
		"inventory":
			open_panel(InventoryPanel.new("view"))
		"wardrobe":
			open_panel(WardrobePanel.new("player"))
		"stats", "bonds", "quests":
			open_panel(InfoPanels.new(m))
		"save":
			open_save_panel("save")
		"quicksave":
			Game.save_game(0)
		"load":
			_load_game()


func _pause_menu() -> void:
	open_panel(ChoicePanel.new("Paused", "", [
		{"label": "Resume"},
		{"label": "Save game", "callback": open_save_panel.bind("save")},
		{"label": "Load game", "callback": open_save_panel.bind("load"), "disabled": not Game.has_save()},
		{"label": "Exit fullscreen" if _is_fullscreen() else "Fullscreen (F11)", "callback": toggle_fullscreen},
		{"label": "Return to title", "callback": _to_title},
		{"label": "Quit", "callback": get_tree().quit},
	], Vector2(380, 380)))


# --- Title -------------------------------------------------------------------------------

func _show_title() -> void:
	title_screen = Control.new()
	title_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene_root.add_child(title_screen)
	var bg := Assets.make_visual(str(DB.cfg("title_background", "")), "Title artwork", "placeholder")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_screen.add_child(bg)
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.05, 0.1, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_screen.add_child(dim)
	var v := VBoxContainer.new()
	v.anchor_left = 0.3
	v.anchor_right = 0.7
	v.anchor_top = 0.18
	v.anchor_bottom = 0.9
	v.add_theme_constant_override("separation", 12)
	title_screen.add_child(v)
	UI.pixel(v)
	var t := UI.world_label(str(DB.cfg("game_title", "Untitled")), 60)
	t.add_theme_constant_override("outline_size", 12)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub := CenterContainer.new()
	v.add_child(sub)
	sub.add_child(UI.banner(str(DB.cfg("game_subtitle", "")), "navy", 18))
	var gap := Control.new()
	gap.custom_minimum_size.y = 26
	v.add_child(gap)
	var card := UI.paper("panel_parchment", 26)
	v.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)
	for b in [UI.button("New Game", _new_game), UI.button("Continue", _load_game, not Game.has_save()),
			UI.button("Load Game", open_save_panel.bind("load"), not Game.has_save()), UI.button("Quit", get_tree().quit)]:
		b.custom_minimum_size = Vector2(0, 46)
		b.add_theme_font_size_override("font_size", 22)
		col.add_child(b)
	var note := UI.world_label("Prototype build — all art is placeholder and can be replaced in res://assets/", 13)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)


func _close_title() -> void:
	if title_screen != null:
		title_screen.queue_free()
		title_screen = null


func _to_title() -> void:
	_close_panels()
	_clear_scenes()
	Game.started = false
	_show_title()


func _new_game() -> void:
	_close_title()
	Game.new_game()
	world.load_map(Game.current_map, Game.player_tile)
	var start := str(DB.cfg("start_scene", ""))
	if start != "":
		play_scene(start)


## Save / load screen (the pause menu, the HUD and the title open it).
func open_save_panel(mode: String) -> void:
	_close_panels()
	var p := SavePanel.new(mode)
	p.load_requested.connect(func(slot: int): _load_game(slot))
	open_panel(p)


func _is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## F11 / Alt+Enter. The UI keeps its pixel size and stays anchored to the
## screen corners and centre (stretch mode "disabled" in project.godot).
func toggle_fullscreen() -> void:
	if _is_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F11 or (event.keycode == KEY_ENTER and event.alt_pressed):
			toggle_fullscreen()
			get_viewport().set_input_as_handled()


func _load_game(slot := -1) -> void:
	if not Game.load_game(slot):
		return
	_close_title()
	_close_panels()
	_clear_scenes()
	world.load_map(Game.current_map, Game.player_tile)


# --- Scene stack ----------------------------------------------------------------------------

func play_scene(id_or_dict) -> void:
	queue.append({"type": "scene", "scene": id_or_dict})
	_pump()


func play_dance(cfg: Dictionary) -> void:
	queue.append({"type": "dance", "config": cfg})
	_pump()


func _pump() -> void:
	if not scene_stack.is_empty() or queue.is_empty() or title_screen != null:
		return
	var job: Dictionary = queue.pop_front()
	_close_panels()
	if job["type"] == "scene":
		var vn := VNScene.new()
		var md: Dictionary = DB.map(Game.current_map)
		vn.setup(job["scene"], str(md.get("scene_background", "")), str(md.get("name", "")))
		vn.finished.connect(_on_scene_finished.bind(vn))
		vn.request_dance.connect(_on_vn_dance)
		_push(vn)
	else:
		_push(_make_dance(job["config"]))


func _make_dance(cfg: Dictionary) -> Control:
	var c := cfg.duplicate()
	if not c.has("venue"):
		c["venue"] = Game.current_map
	var d := DanceScene.new()
	d.setup(c)
	d.finished.connect(_on_dance_finished.bind(d))
	return d


func _push(c: Control) -> void:
	scene_root.add_child(c)
	scene_stack.append(c)
	c.modulate.a = 0.0
	create_tween().tween_property(c, "modulate:a", 1.0, 0.3)


func _pop(c: Control) -> void:
	scene_stack.erase(c)
	c.queue_free()
	Game.queue_progress_check()
	call_deferred("_pump")


func _clear_scenes() -> void:
	queue.clear()
	for c in scene_stack:
		c.queue_free()
	scene_stack.clear()


func _on_scene_finished(vn: Control) -> void:
	_pop(vn)


func _on_vn_dance(cfg: Dictionary) -> void:
	_push(_make_dance(cfg))


func _on_dance_finished(_summary: Dictionary, d: Control) -> void:
	scene_stack.erase(d)
	d.queue_free()
	Game.queue_progress_check()
	if not scene_stack.is_empty() and scene_stack.back().has_method("resume_after_dance"):
		scene_stack.back().resume_after_dance()
	else:
		call_deferred("_pump")


## A short ad-hoc conversation scene (idle lines, gift reactions, refusals).
func quick_scene(cid: String, lines: Array) -> Dictionary:
	var steps: Array = [{"show": "player", "at": "left"}]
	if cid != "narrator":
		steps.append({"show": cid, "at": "right"})
	for l in lines:
		if typeof(l) == TYPE_ARRAY:
			steps.append({"say": str(l[0]), "text": str(l[1])})
		else:
			steps.append({"say": cid, "text": str(l)})
	return {"id": "dynamic", "steps": steps}


# --- Travel ------------------------------------------------------------------------------------

func _warp(map_id: String, x: int, y: int) -> void:
	var tw := create_tween()
	tw.tween_property(fade, "modulate:a", 1.0, 0.18)
	tw.tween_callback(func(): world.load_map(map_id, Vector2i(x, y)))
	tw.tween_property(fade, "modulate:a", 0.0, 0.25)


func _on_fainted() -> void:
	var lost := int(Game.money * 0.2)
	Game.add_money(-lost)
	Game.advance_minutes(6 * 60)
	Game.stamina_now = Game.max_stamina() * 0.5
	Events.stats_changed.emit()
	var f: Array = DB.cfg("faint_location", ["inn", 5, 3])
	world.load_map(str(f[0]), Vector2i(int(f[1]), int(f[2])))
	play_scene(quick_scene("narrator", [["narrator", "Everything goes dark..."],
		["narrator", "You wake up at the inn, aching all over. Someone carried you back. (Lost %d coins, 6 hours passed.)" % lost]]))


# --- NPC interaction ---------------------------------------------------------------------------

func _on_npc(cid: String) -> void:
	var def: Dictionary = DB.character(cid)
	var who = world.npcs.get(cid, null)
	if who != null and str(who.activity) == "sleep":
		Events.notify.emit("%s is fast asleep. Better not wake them." % def.get("name", cid))
		return
	if who != null and str(who.activity) in world.PRIVATE_ACTIVITIES:
		Events.notify.emit("%s is %s. Give them some privacy." % [def.get("name", cid), who.activity])
		return
	var st: Dictionary = Game.char_state(cid)
	var met: bool = st.get("met", false)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	var tok := CharacterPortrait.new(cid, true)
	tok.custom_minimum_size = Vector2(64, 64)
	header.add_child(tok)
	var hv := VBoxContainer.new()
	header.add_child(hv)
	hv.add_child(UI.label("%s — %s" % [def.get("name", cid), def.get("race", "")], 18, UI.ACCENT))
	if met:
		hv.add_child(UI.label("Love %d (%s)   Obedience %d (%s)" % [Game.love(cid), Game.tier_name(Game.love(cid), "love"),
			Game.obedience(cid), Game.tier_name(Game.obedience(cid), "obedience")], 14))
	else:
		hv.add_child(UI.label("You haven't been introduced.", 14, UI.MUTED))
	var dance: Dictionary = def.get("dance", {})
	var opts: Array = [{"label": "Talk", "callback": _talk.bind(cid)}]
	if met and not def.get("favours", []).is_empty():
		opts.append({"label": "Ask a favour", "callback": _favours.bind(cid),
			"detail": "You have %d favour with %s. Earn more by doing chores." % [Game.favour(cid), def.get("name", cid)]})
	if met:
		opts.append({"label": "Give a gift", "callback": _gift.bind(cid)})
		opts.append({"label": "Invite to dance", "callback": _invite.bind(cid)})
		opts.append({"label": "Change %s's outfit" % def.get("name", cid), "callback": _dress.bind(cid)})
	if def.has("shop"):
		opts.append({"label": "Browse wares", "callback": _open_shop.bind(str(def["shop"]))})
	opts.append({"label": "Leave"})
	var cp := ChoicePanel.new(str(def.get("name", cid)), "", opts, Vector2(460, 420))
	cp.header = header
	open_panel(cp)


## Favours a character will do in return for chores ("favours" in characters.json:
## {"id", "name", "cost", "detail", "say", "effects"}).
func _favours(cid: String) -> void:
	var def: Dictionary = DB.character(cid)
	var have := Game.favour(cid)
	var opts: Array = []
	for f in def.get("favours", []):
		var cost := int(f.get("cost", 1))
		var short := have < cost
		opts.append({"label": str(f.get("name", "?")), "callback": _use_favour.bind(cid, f), "disabled": short,
			"tooltip": "Needs %d favour" % cost if short else "",
			"detail": str(f.get("detail", "")) + "\ncosts %d favour" % cost + ("\n✗ You have %d favour." % have if short else "")})
	opts.append({"label": "Back"})
	open_panel(ChoicePanel.new("Ask %s a favour" % def.get("name", cid), "Favour with %s: %d" % [def.get("name", cid), have], opts, Vector2(560, 480)))


func _use_favour(cid: String, f: Dictionary) -> void:
	Game.add_favour(cid, -int(f.get("cost", 1)))
	Rules.apply(f.get("effects", {}))
	var say := str(f.get("say", "\"Anything for a friend.\""))
	open_panel(ChoicePanel.new(DB.char_name(cid), say, [{"label": "Thanks!"}], Vector2(500, 300)))


func _talk(cid: String) -> void:
	var sid := Game.pick_talk_scene(cid)
	var st: Dictionary = Game.char_state(cid)
	if st.get("met", false) and Game.can_talk_bonus(cid):
		Game.change_love(cid, 1, true)
	Game.mark_talked(cid)
	if sid != "":
		play_scene(sid)
		return
	Game.meet(cid)
	var lines: Array = DB.character(cid).get("idle_lines", ["..."])
	play_scene(quick_scene(cid, [lines.pick_random()]))


func _gift(cid: String) -> void:
	var p := InventoryPanel.new("gift", cid)
	p.item_chosen.connect(func(item_id: String):
		p.close()
		var r := Game.give_gift(cid, item_id)
		if not r.get("ok", false):
			Events.notify.emit(str(r.get("text", "")))
			return
		var note := ""
		if int(r.get("love", 0)) != 0:
			note = "(%s — Love %+d)" % [str(r["reaction"]).capitalize(), int(r["love"])]
		var lines: Array = [str(r["text"])]
		if note != "":
			lines.append(["narrator", note])
		play_scene(quick_scene(cid, lines))
	)
	open_panel(p)


## Somewhere with room to dance: outdoors, a map marked "dance_ok" (dance hall,
## tavern) or a room marked "dance_ok" (the manor's living room).
func can_dance_here() -> bool:
	var md: Dictionary = DB.map(Game.current_map)
	if not md.get("indoor", false) or md.get("dance_ok", false):
		return true
	return bool(world.room_at(world.player.tile).get("dance_ok", false)) if world != null and world.player != null else false


func _invite(cid: String) -> void:
	var dance: Dictionary = DB.character(cid).get("dance", {})
	if not Rules.check(dance.get("invite_if", null)):
		play_scene(quick_scene(cid, [str(dance.get("invite_refuse", "Not now."))]))
		return
	if not can_dance_here():
		play_scene(quick_scene(cid, ["Here? There's no room to dance. Ask me at the dance hall — or somewhere with a proper floor."]))
		return
	if Game.stamina_now < 10:
		Events.notify.emit("You're too tired to dance. Eat something or rest.")
		return
	play_dance({"partner": cid})


func _dress(cid: String) -> void:
	var def: Dictionary = DB.character(cid)
	if not Rules.check(def.get("dress_up_if", {"not_flag": "__never__"})):
		play_scene(quick_scene(cid, [str(def.get("dress_up_refuse", "I'll choose my own clothes, thank you."))]))
		return
	open_panel(WardrobePanel.new(cid))


# --- Map objects ----------------------------------------------------------------------------------

func _on_object(o: Dictionary) -> void:
	var t := str(o.get("type", ""))
	match t:
		"door", "exit":
			if o.has("if_enter") and not Rules.check(o["if_enter"]):
				Events.notify.emit(str(o.get("locked_text", "It's locked.")))
				return
			_warp(str(o["target"]), int(o.get("tx", 1)), int(o.get("ty", 1)))
		"shop":
			_open_shop(str(o.get("shop", "")))
		"job":
			_open_jobs(o)
		"bed":
			_bed(o)
		"wardrobe":
			open_panel(WardrobePanel.new("player"))
		"pickup":
			var qty := int(o.get("qty", 1))
			Game.inventory.add(str(o["item"]), qty)
			Game.set_flag("picked_" + str(o.get("id", "")))
			Events.notify.emit("Picked up %s x%d" % [DB.item(str(o["item"])).get("name", o["item"]), qty])
			Rules.apply(o.get("effects", {}))
			world.refresh_objects()
		"sign":
			open_panel(ChoicePanel.new(str(o.get("label", "Sign")), str(o.get("text", "")), [{"label": "OK"}], Vector2(480, 260)))
		"dance_floor":
			_dance_floor(o)
		"train":
			_train()
		"inspect":
			for e in o.get("scenes", []):
				if Rules.check(e.get("if", null)):
					play_scene(str(e["scene"]))
					return
			open_panel(ChoicePanel.new(str(o.get("label", "")), str(o.get("text", "Nothing happens.")), [{"label": "OK"}], Vector2(480, 280)))
		_:
			Events.notify.emit(str(o.get("text", o.get("label", ""))))


func _open_shop(shop_id: String) -> void:
	var shop: Dictionary = DB.shops.get(shop_id, {})
	var keeper := str(shop.get("keeper", ""))
	if keeper != "" and not keeper in world.npcs_present():
		Events.notify.emit("%s isn't at the counter right now." % DB.char_name(keeper))
		return
	var hrs: Array = shop.get("hours", [0, 24])
	if not Rules.hour_in(Game.hour, int(hrs[0]), int(hrs[1])):
		Events.notify.emit("Closed. Open %02d:00 – %02d:00." % [int(hrs[0]), int(hrs[1])])
		return
	open_panel(ShopPanel.new(shop_id))


func _job_block_reason(j: Dictionary, jid := "") -> String:
	if str(j.get("type", "")) == "chore" and jid != "" and Game.chore_done_today(jid):
		return "Already done today"
	var open: Array = j.get("open", [0, 24])
	if not Rules.hour_in(Game.hour, int(open[0]), int(open[1])):
		return "Available %02d:00 – %02d:00" % [int(open[0]), int(open[1])]
	if not Rules.check(j.get("requires", null)):
		return Rules.explain(j.get("requires", null))
	if Game.stamina_now < float(j.get("stamina", 0)):
		return "Too tired (needs %d stamina)" % int(j.get("stamina", 0))
	if Game.money < int(j.get("cost", 0)):
		return "Costs %d coins" % int(j.get("cost", 0))
	return ""


func _open_jobs(o: Dictionary) -> void:
	var opts: Array = []
	for jid in o.get("jobs", []):
		var j: Dictionary = DB.jobs.get(str(jid), {})
		var reason := _job_block_reason(j, str(jid))
		var parts: Array = []
		if j.has("hours"):
			parts.append("%sh" % str(j["hours"]))
		if int(j.get("pay", 0)) > 0:
			parts.append("pay ~%d" % _job_pay(j))
		if str(j.get("type", "")) == "dance":
			parts.append("pay by rank")
		if int(j.get("cost", 0)) > 0:
			parts.append("costs %d" % int(j["cost"]))
		if int(j.get("stamina", 0)) > 0:
			parts.append("stamina -%d" % int(j["stamina"]))
		var gains: Array = []
		for s in j.get("xp", {}):
			gains.append(DB.stat_name(str(s)))
		if not gains.is_empty():
			parts.append("trains " + ", ".join(gains))
		for c in j.get("favour", {}):
			parts.append("favour %s +%d" % [DB.char_name(str(c)), int(j["favour"][c])])
		if str(j.get("type", "")) == "chore":
			parts.append("once a day")
		var detail := str(j.get("description", "")) + "\n" + " · ".join(parts)
		if reason != "":
			detail += "\n✗ " + reason
		opts.append({"label": str(j.get("name", jid)), "callback": _do_job.bind(str(jid)), "disabled": reason != "", "tooltip": reason, "detail": detail})
	opts.append({"label": "Leave"})
	open_panel(ChoicePanel.new(str(o.get("label", "Work & Training")), "", opts, Vector2(640, 520)))


func _job_pay(j: Dictionary) -> int:
	var pay := int(j.get("pay", 0))
	for s in j.get("pay_stat", {}):
		pay += int(float(j["pay_stat"][s]) * Game.stat(str(s)))
	return pay


func _do_job(jid: String) -> void:
	var j: Dictionary = DB.jobs.get(jid, {})
	if str(j.get("type", "")) == "dance":
		var dcfg: Dictionary = j.get("dance", {})
		play_dance({"partner": "", "style": str(dcfg.get("style", "")), "job": jid, "max_steps": int(dcfg.get("max_steps", 5)),
			"intro": str(dcfg.get("intro", ""))})
		return
	Game.add_money(-int(j.get("cost", 0)))
	Game.change_stamina(-float(j.get("stamina", 0)))
	Game.advance_minutes(int(float(j.get("hours", 1)) * 60.0))
	var pay := _job_pay(j)
	if pay > 0:
		Game.add_money(pay)
	for s in j.get("xp", {}):
		Game.add_stat_xp(str(s), int(j["xp"][s]))
	for item_id in j.get("items", {}):
		Game.inventory.add(str(item_id), int(j["items"][item_id]))
	Rules.apply(j.get("effects", {}))
	if str(j.get("type", "work")) == "work":
		Game.set_flag("did_job")
	var text := str(j.get("result_text", "Done."))
	if pay > 0:
		text += "\n\nEarned %d coins." % pay
	if str(j.get("type", "")) == "chore":
		Game.chores_done[jid] = Game.day
		var got: Array = []
		for c in j.get("favour", {}):
			Game.add_favour(str(c), int(j["favour"][c]))
			got.append("%s +%d" % [DB.char_name(str(c)), int(j["favour"][c])])
		if not got.is_empty():
			text += "\n\nFavour earned: " + ", ".join(got) + "."
	open_panel(ChoicePanel.new(str(j.get("name", jid)), text, [{"label": "OK"}], Vector2(480, 300)))


func _bed(o: Dictionary) -> void:
	var home := bool(o.get("home", false))     # your own bed: always free
	var price := 0 if home else int(o.get("price", DB.cfg("inn_price", 10)))
	var free := home or Game.has_flag("inn_free_night")
	var label := "Sleep until morning" if home else "Sleep until morning (%s)" % ("free tonight" if free else "%d coins" % price)
	open_panel(ChoicePanel.new(str(o.get("label", "Bed")), "A soft bed. Sleeping restores stamina and magic.", [
		{"label": label, "callback": _sleep.bind(price, free), "disabled": not free and Game.money < price},
		{"label": "Rest for 2 hours", "callback": _rest},
		{"label": "Cancel"},
	], Vector2(460, 300)))


func _rest() -> void:
	Game.advance_minutes(120)
	Game.change_stamina(Game.max_stamina() * 0.25)
	Events.notify.emit("You rest for a while.")


func _sleep(price: int, free: bool) -> void:
	if free and price > 0:
		Game.clear_flag("inn_free_night")
	elif not Game.add_money(-price):
		return
	Game.sleep(7)
	Events.notify.emit("Day %d. You wake up refreshed." % Game.day)


func _dance_floor(o: Dictionary) -> void:
	var opts: Array = []
	for cid in world.npcs_present():
		var dance: Dictionary = DB.character(str(cid)).get("dance", {})
		var ok := Rules.check(dance.get("invite_if", null))
		opts.append({"label": "Dance with %s" % DB.char_name(str(cid)), "callback": _invite.bind(str(cid)),
			"disabled": not ok, "tooltip": "" if ok else "%s isn't willing yet." % DB.char_name(str(cid))})
	opts.append({"label": "Practice alone", "callback": func(): play_dance({"partner": "", "max_steps": 5}),
		"disabled": Game.stamina_now < 10, "detail": "Solo practice in front of whoever is watching."})
	opts.append({"label": "Leave"})
	open_panel(ChoicePanel.new(str(o.get("label", "Dance Floor")), "Who will you dance with?", opts, Vector2(480, 420)))


func _train() -> void:
	var opts: Array = []
	for did in DB.destinations:
		var d: Dictionary = DB.destinations[did]
		if str(d.get("map", "")) == Game.current_map and not d.has("scene"):
			continue
		var ok := Rules.check(d.get("if", null))
		var price := int(d.get("price", 0))
		opts.append({"label": "%s%s" % [d.get("name", did), "  (%d coins)" % price if price > 0 else ""],
			"callback": _travel.bind(str(did)), "disabled": not ok or Game.money < price,
			"detail": str(d.get("description", "")) if ok else str(d.get("locked_text", "The line is blocked."))})
	opts.append({"label": "Stay"})
	open_panel(ChoicePanel.new("Railway", "The old steam train hisses at the platform.", opts, Vector2(540, 420)))


func _travel(did: String) -> void:
	var d: Dictionary = DB.destinations[did]
	Game.add_money(-int(d.get("price", 0)))
	Game.advance_minutes(int(float(d.get("hours", 1)) * 60))
	if d.has("scene"):
		play_scene(str(d["scene"]))
	if d.has("map") and DB.maps.has(str(d["map"])):
		_warp(str(d["map"]), int(d.get("x", 1)), int(d.get("y", 1)))
