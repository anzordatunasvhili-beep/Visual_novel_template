extends Control
## Dance mode. Replaces the isometric view with a visual-novel style stage:
## background, the two dancers' portraits, a movement list, a movement preview
## popup (video/GIF or placeholder), a timing check, partner reactions and a
## results screen. All rules live in DanceSession.

const UI = preload("res://scripts/ui/ui_theme.gd")
const DanceSession = preload("res://scripts/dance/dance_session.gd")
const CharacterPortrait = preload("res://scripts/ui/character_portrait.gd")
const WardrobePanel = preload("res://scripts/ui/wardrobe_panel.gd")
const ChoicePanel = preload("res://scripts/ui/choice_panel.gd")
const DanceStage = preload("res://scripts/scenes/dance_stage.gd")

signal finished(summary: Dictionary)

var session := DanceSession.new()
var config: Dictionary = {}
var selected := ""
var _timing_params: Dictionary = {}

var _bg: Control
var _stage: DanceStage
var _title: Label
var _step_l: Label
var _harmony: ProgressBar
var _harmony_l: Label
var _stamina: ProgressBar
var _mana: ProgressBar
var _chips: HBoxContainer
var _move_list: VBoxContainer
var _preview: PanelContainer
var _preview_body: VBoxContainer
var _timing: TimingBar
var _speaker: Label
var _line: Label
var _grade: Label
var _actions: HBoxContainer
var _style_ob: OptionButton
var _results: PanelContainer


class TimingBar extends Control:
	signal hit(offset: float)
	var params: Dictionary = {}
	var pos := 0.0
	var dir := 1.0
	var running := false
	var bounces := 0
	var move_name := ""

	func start(p: Dictionary, mname: String) -> void:
		params = p
		move_name = mname
		pos = 0.0
		dir = 1.0
		bounces = 0
		running = true
		visible = true

	func _process(delta: float) -> void:
		if not running:
			return
		pos += dir * float(params.get("speed", 1.0)) * delta
		if pos >= 1.0:
			pos = 1.0
			dir = -1.0
			bounces += 1
		elif pos <= 0.0:
			pos = 0.0
			dir = 1.0
			bounces += 1
		if bounces >= 4:
			press()
		queue_redraw()

	func press() -> void:
		if running:
			running = false
			hit.emit(pos - float(params.get("center", 0.5)))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			press()
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.08, 0.06, 0.1, 0.92))
		draw_rect(r, Color("#c9a86a"), false, 2.0)
		var bar := Rect2(24, size.y * 0.45, size.x - 48, size.y * 0.3)
		draw_rect(bar, Color(0.2, 0.17, 0.24))
		if params.is_empty():
			return
		var c := float(params["center"])
		var z := float(params["zone"])
		var p := float(params["perfect"])
		draw_rect(Rect2(bar.position.x + (c - z * 0.5) * bar.size.x, bar.position.y, z * bar.size.x, bar.size.y), Color("#6aa86a"))
		draw_rect(Rect2(bar.position.x + (c - p * 0.5) * bar.size.x, bar.position.y, p * bar.size.x, bar.size.y), Color("#e6b85c"))
		var mx := bar.position.x + pos * bar.size.x
		draw_line(Vector2(mx, bar.position.y - 10), Vector2(mx, bar.end.y + 10), Color.WHITE, 4.0)
		var font := ThemeDB.fallback_font
		draw_string(font, Vector2(0, 26), "%s — press SPACE or click on the beat!" % move_name, HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color("#f3e9d2"))


func setup(cfg: Dictionary) -> void:
	config = cfg
	session.setup(cfg)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var map_def: Dictionary = DB.map(session.venue)
	var bg_path := str(config.get("background", map_def.get("scene_background", "")))
	if Assets.exists(bg_path):
		_bg = Assets.make_visual(bg_path, "%s — Dance Scene" % map_def.get("name", session.venue))
	else:
		var plain := ColorRect.new()     # no background art yet: a quiet backdrop
		plain.color = Color("#2a2433")
		_bg = plain
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.25)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	# The dancers, animated together on the right (layered art: bodies + worn clothes).
	_stage = DanceStage.new([session.partner, "player"] if session.partner != "" else ["player"])
	_anchor(_stage, 0.565, 0.99, 0.02, 0.79)
	add_child(_stage)

	_build_top()
	_build_move_list()
	_build_preview()
	_build_dialogue()
	_build_actions()

	_timing = TimingBar.new()
	_anchor(_timing, 0.02, 0.55, 0.38, 0.6)
	_timing.visible = false
	_timing.hit.connect(_on_hit)
	add_child(_timing)

	_grade = UI.label("", 54, UI.ACCENT)
	_grade.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_grade.add_theme_color_override("font_outline_color", Color.BLACK)
	_grade.add_theme_constant_override("outline_size", 10)
	_anchor(_grade, 0.02, 0.55, 0.26, 0.36)
	_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_grade)

	var opener := str(config.get("intro", ""))
	if opener == "":
		if session.partner != "":
			opener = str(DB.character(session.partner).get("dance", {}).get("intro_lines", ["Shall we?"]).pick_random())
		else:
			opener = "The room quiets down. All eyes are on you."
	_say(session.partner if session.partner != "" else "narrator", opener)
	_refresh()


func _anchor(c: Control, l: float, r: float, t: float, b: float) -> void:
	c.anchor_left = l
	c.anchor_right = r
	c.anchor_top = t
	c.anchor_bottom = b


func _panel(l: float, r: float, t: float, b: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.style("panel_page", 10))
	UI.pixel(p)
	_anchor(p, l, r, t, b)
	add_child(p)
	return p


func _build_top() -> void:
	var p := _panel(0.02, 0.555, 0.02, 0.19)
	var v := VBoxContainer.new()
	p.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_title = UI.label("", 20, UI.ACCENT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_title)
	_step_l = UI.label("", 16)
	row.add_child(_step_l)
	var hr := HBoxContainer.new()
	v.add_child(hr)
	hr.add_child(UI.label("Harmony", 14, UI.MUTED))
	_harmony = UI.bar(UI.ACCENT, 0, 100, 14)
	_harmony.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_harmony.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hr.add_child(_harmony)
	_harmony_l = UI.label("", 14)
	hr.add_child(_harmony_l)
	var sr := HBoxContainer.new()
	v.add_child(sr)
	sr.add_child(UI.label("Stamina", 13, UI.MUTED))
	_stamina = UI.bar(UI.STAMINA, 0, 1, 10)
	_stamina.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stamina.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_child(_stamina)
	sr.add_child(UI.label("Magic", 13, UI.MUTED))
	_mana = UI.bar(UI.MANA, 0, 1, 10)
	_mana.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mana.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_child(_mana)
	_chips = HBoxContainer.new()
	_chips.add_theme_constant_override("separation", 4)
	v.add_child(_chips)


func _build_move_list() -> void:
	var p := _panel(0.02, 0.28, 0.2, 0.72)
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UI.label("Dance movements", 16, UI.ACCENT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_move_list = VBoxContainer.new()
	_move_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_move_list)


func _build_preview() -> void:
	_preview = _panel(0.29, 0.555, 0.2, 0.72)
	_preview_body = VBoxContainer.new()
	_preview_body.add_theme_constant_override("separation", 4)
	_preview.add_child(_preview_body)
	_preview.visible = false


func _build_dialogue() -> void:
	var p := _panel(0.02, 0.98, 0.81, 0.98)
	var v := VBoxContainer.new()
	p.add_child(v)
	_speaker = UI.label("", 18, UI.ACCENT)
	v.add_child(_speaker)
	_line = UI.label("", 18)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(_line)


func _build_actions() -> void:
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", 8)
	_anchor(_actions, 0.02, 0.555, 0.73, 0.8)
	add_child(_actions)
	_actions.add_child(UI.label("Style:", 15, UI.LIGHT))
	_style_ob = OptionButton.new()
	_style_ob.item_selected.connect(_on_style_selected)
	_actions.add_child(_style_ob)
	_actions.add_child(UI.button("Change Clothing", _change_clothing))
	_actions.add_child(UI.button("Talk", _talk))
	_actions.add_child(UI.button("End Dance", _end_dance))


# --- Refresh ----------------------------------------------------------------------

func _refresh() -> void:
	var st: Dictionary = DB.style(session.style)
	var with_text := (" with " + DB.char_name(session.partner)) if session.partner != "" else " — solo performance"
	_title.text = str(st.get("name", session.style)) + with_text
	_step_l.text = "Step %d / %d" % [session.steps.size(), session.max_steps]
	_harmony.value = session.harmony
	_harmony_l.text = "%d  (rank %s)" % [int(session.harmony), session.rank()]
	_stamina.max_value = Game.max_stamina()
	_stamina.value = Game.stamina_now
	_mana.max_value = maxf(1.0, Game.max_mana())
	_mana.value = Game.mana_now

	_style_ob.clear()
	var styles := session.available_styles()
	for i in styles.size():
		_style_ob.add_item(str(DB.style(str(styles[i])).get("name", styles[i])), i)
		_style_ob.set_item_metadata(i, styles[i])
		if str(styles[i]) == session.style:
			_style_ob.select(i)

	UI.clear(_chips)
	for s in session.steps:
		var col: Color = {"perfect": UI.ACCENT, "good": Color("#7cc66b"), "miss": Color("#e05a5a")}[s["grade"]]
		var chip := UI.label(" %s " % s["name"], 12, Color.BLACK)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", UI.box(col, col, 0, 6, 2))
		pc.add_child(chip)
		_chips.add_child(pc)

	UI.clear(_move_list)
	for mid in session.moves_for_style():
		var m: Dictionary = DB.move(mid)
		var reason := session.check_move(mid)
		var unlocked := Game.is_move_unlocked(mid)
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.theme_type_variation = "ListButton"
		b.text = str(m.get("name", mid))
		if not unlocked:
			b.icon = UI.tex("icon_lock")
		b.text += "  · %s" % str(m.get("category", "")).capitalize()
		b.tooltip_text = reason if reason != "" else str(m.get("description", ""))
		if reason != "":
			b.modulate = Color(1, 1, 1, 0.55)
		b.toggle_mode = true
		b.button_pressed = mid == selected
		b.pressed.connect(_select.bind(mid))
		_move_list.add_child(b)
	if selected != "":
		_show_preview(selected)


func _select(mid: String) -> void:
	selected = mid
	_refresh()


func _show_preview(mid: String) -> void:
	var m: Dictionary = DB.move(mid)
	_preview.visible = true
	UI.clear(_preview_body)
	_preview_body.add_child(UI.label("Dance movement: %s" % m.get("name", mid), 17, UI.ACCENT))
	# The stage previews the move; a preview video/image is shown too if one exists.
	_stage.play(mid)
	if Assets.exists(str(m.get("preview", ""))):
		var vis := Assets.make_visual(str(m.get("preview", "")), str(m.get("name", mid)), "dance preview")
		vis.custom_minimum_size = Vector2(0, 120)
		_preview_body.add_child(vis)
	var d := UI.label(str(m.get("description", "")), 13)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	_preview_body.add_child(d)
	var stars := "★".repeat(int(m.get("difficulty", 1))) + "☆".repeat(maxi(0, 5 - int(m.get("difficulty", 1))))
	var info := "%s · %s · Difficulty %s\nStamina %d" % [DB.style(str(m.get("style", ""))).get("name", ""), str(m.get("category", "")).capitalize(), stars, int(m.get("stamina", 0))]
	if int(m.get("mana", 0)) > 0:
		info += " · Magic %d" % int(m.get("mana", 0))
	var req: Dictionary = m.get("req", {})
	if not req.is_empty():
		var parts: Array = []
		for s in req:
			parts.append("%s %d" % [DB.stat_name(str(s)), int(req[s])])
		info += "\nRequires: " + ", ".join(parts)
	var ob := session.outfit_bonus(mid)
	if ob > 0.0:
		info += "\nOutfit bonus: +%d%%" % int(ob * 100)
	if session.partner != "" and Game.love(session.partner) >= 25:
		var pd: Dictionary = DB.character(session.partner).get("dance", {})
		if mid in pd.get("favorite_moves", []):
			info += "\n%s loves this movement." % DB.char_name(session.partner)
		elif mid in pd.get("disliked_moves", []):
			info += "\n%s seems to dislike this movement." % DB.char_name(session.partner)
	_preview_body.add_child(UI.label(info, 13, UI.MUTED))
	var reason := session.check_move(mid)
	if reason != "":
		var rl := UI.label(reason, 13, UI.BAD)
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD
		_preview_body.add_child(rl)
	var row := HBoxContainer.new()
	_preview_body.add_child(row)
	row.add_child(UI.button("Perform", _perform, reason != "", reason))
	row.add_child(UI.button("Different move", _close_preview))
	_preview_body.add_child(UI.label("Or change style / clothing, talk, or end the dance below.", 12, UI.MUTED))


func _close_preview() -> void:
	selected = ""
	_stage.play("idle")
	_preview.visible = false
	_refresh()


# --- Actions ------------------------------------------------------------------------

func _perform() -> void:
	var reason := session.check_move(selected)
	if reason != "":
		_partner_refuses(reason)
		return
	_timing_params = session.timing_params(selected)
	_preview.visible = false
	_actions.visible = false
	_stage.play(selected)
	_timing.start(_timing_params, str(DB.move(selected).get("name", selected)))


func _on_hit(offset: float) -> void:
	var step := session.perform(selected, offset, _timing_params)
	var grade := str(step["grade"])
	_grade.text = {"perfect": "PERFECT!", "good": "Good", "miss": "Miss..."}[grade]
	_grade.modulate = Color.WHITE
	var tw := create_tween()
	tw.tween_interval(0.7)
	tw.tween_property(_grade, "modulate:a", 0.0, 0.4)
	if grade == "miss":
		_stage.play(selected, false, "miss")
	_stage.pivot_offset = _stage.size * 0.5
	var t2 := create_tween()
	t2.tween_property(_stage, "scale", Vector2(1.03, 1.03) if grade != "miss" else Vector2(0.98, 0.98), 0.12)
	t2.tween_property(_stage, "scale", Vector2.ONE, 0.2)
	var extra := ""
	if float(step["flow"]) > 1.05:
		extra = "  (flow bonus)"
	elif float(step["flow"]) < 0.8:
		extra = "  (repetitive)"
	_say(session.partner if session.partner != "" else "narrator", str(step["reaction"]) + extra)
	await get_tree().create_timer(0.6).timeout
	_stage.play("idle")
	_timing.visible = false
	_actions.visible = true
	selected = ""
	_preview.visible = false
	_refresh()
	if session.ended:
		_end_dance()


func _partner_refuses(reason: String) -> void:
	if session.partner != "" and ("trust" in reason or "lead" in reason):
		var lines: Array = DB.character(session.partner).get("dance", {}).get("refuse_lines", [])
		if not lines.is_empty():
			_say(session.partner, str(lines.pick_random()) + "\n(%s)" % reason)
			return
	_say("narrator", reason)


func _on_style_selected(i: int) -> void:
	var sid := str(_style_ob.get_item_metadata(i))
	if sid == session.style:
		return
	session.change_style(sid)
	selected = ""
	_preview.visible = false
	_say("narrator", "You shift into %s. The transition costs a little harmony." % DB.style(sid).get("name", sid))
	_refresh()


func _change_clothing() -> void:
	if session.partner != "" and Rules.check(DB.character(session.partner).get("dress_up_if", {"not_flag": "__never__"})):
		var cp := ChoicePanel.new("Change clothing", "Whose outfit do you want to change?", [
			{"label": "My outfit", "callback": _open_wardrobe.bind("player")},
			{"label": "%s's outfit" % DB.char_name(session.partner), "callback": _open_wardrobe.bind(session.partner)},
		], Vector2(420, 260))
		add_child(cp)
	else:
		_open_wardrobe("player")


func _open_wardrobe(id: String) -> void:
	var wp := WardrobePanel.new(id)
	wp.closed.connect(_refresh)
	add_child(wp)


func _talk() -> void:
	_say(session.partner if session.partner != "" else "narrator", session.talk())


func _end_dance() -> void:
	if _results != null:
		return
	var summary := session.finish()
	summary["pay"] = 0
	var job: Dictionary = DB.jobs.get(str(config.get("job", "")), {})
	if not job.is_empty():
		var pay := int(job.get("dance", {}).get("pay_per_rank", {}).get(summary["rank"], 0))
		if session.steps.is_empty():
			pay = 0
		summary["pay"] = pay
		if pay > 0:
			Game.add_money(pay)
		Game.add_stat_xp("reputation", ["D", "C", "B", "A", "S"].find(summary["rank"]) + 1)
		Game.set_flag("did_job")
	Rules.apply(config.get("on_end", {}))
	_show_results(summary)


func _show_results(summary: Dictionary) -> void:
	_preview.visible = false
	_actions.visible = false
	_timing.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.04, 0.08, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_results = PanelContainer.new()
	_results.add_theme_stylebox_override("panel", UI.style("panel_page", 18))
	UI.pixel(_results)
	_results.custom_minimum_size = Vector2(560, 0)
	center.add_child(_results)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_results.add_child(v)
	var rank := str(summary["rank"])
	var rank_i := maxi(0, ["D", "C", "B", "A", "S"].find(rank))

	var hb := CenterContainer.new()
	v.add_child(hb)
	hb.add_child(UI.banner("Dance Complete", "navy", 20))
	var st_name := str(DB.style(session.style).get("name", session.style))
	var sub := UI.label(st_name + (" with " + DB.char_name(session.partner) if session.partner != "" else " - solo"), 15, UI.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)

	# Rank medal: the letter in a frame, five stars under it.
	var mc := CenterContainer.new()
	v.add_child(mc)
	var medal := UI.paper("panel_frame", 10)
	medal.custom_minimum_size = Vector2(150, 0)
	mc.add_child(medal)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 2)
	medal.add_child(mv)
	var big := UI.label(rank, 64, [UI.MUTED, UI.TEXT, UI.ACCENT, UI.GOLD, UI.LOVE][rank_i])
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.add_theme_color_override("font_outline_color", UI.INK)
	big.add_theme_constant_override("outline_size", 6)
	mv.add_child(big)
	var stars := HBoxContainer.new()
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	stars.add_theme_constant_override("separation", 2)
	mv.add_child(stars)
	for k in 5:
		stars.add_child(UI.icon("star" if k <= rank_i else "star_dark", 20))
	var words := ["Clumsy", "Decent", "Graceful", "Brilliant", "Breathtaking"]
	var wl := UI.label(words[rank_i], 14, UI.MUTED)
	wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.add_child(wl)

	# Numbers as three small cards.
	var nums := HBoxContainer.new()
	nums.add_theme_constant_override("separation", 8)
	v.add_child(nums)
	for pair in [["Movements", str(summary["steps"])], ["Score", str(summary["score"])], ["Harmony", str(int(session.harmony))]]:
		var c := UI.paper("panel_card", 8)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nums.add_child(c)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 0)
		c.add_child(cv)
		var n := UI.label(pair[1], 24, UI.TEXT)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(n)
		var l := UI.label(pair[0], 13, UI.MUTED)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(l)

	# Partner: how they feel about it.
	if session.partner != "":
		var pc := UI.paper("panel_card", 8)
		v.add_child(pc)
		var ph := HBoxContainer.new()
		ph.add_theme_constant_override("separation", 10)
		pc.add_child(ph)
		var tok := CharacterPortrait.new(session.partner, true)
		tok.custom_minimum_size = Vector2(44, 44)
		ph.add_child(tok)
		var nl2 := UI.label(DB.char_name(session.partner), 17, UI.TEXT)
		nl2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ph.add_child(nl2)
		var lv := int(summary["love"])
		var ob := int(summary["obedience"])
		ph.add_child(UI.icon("heart" if lv >= 0 else "heart_pale", 22))
		ph.add_child(UI.chip("Love %+d" % lv, "pill_cream", UI.LOVE if lv >= 0 else UI.BAD, 14))
		ph.add_child(UI.chip("Obedience %+d" % ob, "pill_cream", UI.OBEDIENCE if ob >= 0 else UI.BAD, 14))

	# Experience and earnings.
	if not (summary["xp"] as Dictionary).is_empty() or int(summary["pay"]) > 0:
		var xf := HFlowContainer.new()
		xf.alignment = FlowContainer.ALIGNMENT_CENTER
		xf.add_theme_constant_override("h_separation", 6)
		xf.add_theme_constant_override("v_separation", 6)
		v.add_child(xf)
		for s in summary["xp"]:
			xf.add_child(UI.chip("%s +%d" % [DB.stat_name(str(s)), int(summary["xp"][s])], "pill_navy", UI.LIGHT, 13))
		if int(summary["pay"]) > 0:
			var coin := HBoxContainer.new()
			coin.add_theme_constant_override("separation", 4)
			coin.add_child(UI.icon("coin", 20))
			coin.add_child(UI.label("+%d coins" % int(summary["pay"]), 15, UI.GOLD))
			xf.add_child(coin)

	var go := UI.button("Continue", func(): finished.emit(summary))
	go.custom_minimum_size.y = 40
	v.add_child(go)


func _say(who: String, text: String) -> void:
	_speaker.text = "" if who == "narrator" else DB.char_name(who)
	_line.text = text


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("advance") and _timing.running:
		_timing.press()
		get_viewport().set_input_as_handled()
