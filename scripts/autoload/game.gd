extends Node
## Runtime game state: player stats, money, clock, flags, inventories,
## relationships, clothing, quests and unlocked dance moves. Everything here is
## plain data so it can be saved to JSON and restored.

const Inventory = preload("res://scripts/core/inventory.gd")
const STAT_IDS := ["stamina", "strength", "agility", "rhythm", "technique", "expression",
	"charisma", "reputation", "empathy", "magical_energy", "control", "resonance"]
const SAVE_VERSION := 1

var started := false
var clock_paused := true
var money := 0
var day := 1
var hour := 7
var minute := 0
var flags: Dictionary = {}
var stats: Dictionary = {}          # id -> {"level": int, "xp": int}
var stamina_now := 0.0
var mana_now := 0.0
var chars: Dictionary = {}          # id -> runtime state, see _make_char_state
var quests: Dictionary = {}         # id -> {"stage": int, "done": bool}
var unlocked_moves: Dictionary = {}
var current_map := ""
var chores_done: Dictionary = {}   # chore job id -> day it was last done (chores are once a day)
var current_room := ""   # name of the room the player is in (indoor maps with "rooms")
var player_tile := Vector2i.ZERO
var last_dance: Dictionary = {}

var _minute_acc := 0.0
var _progress_pending := false

var inventory: Inventory:
	get:
		return chars["player"]["inventory"]


# --- Lifecycle ---------------------------------------------------------------

func new_game() -> void:
	chores_done = {}
	money = int(DB.cfg("start_money", 20))
	day = 1
	hour = int(DB.cfg("start_hour", 8))
	minute = 0
	flags = {}
	quests = {}
	unlocked_moves = {}
	last_dance = {}
	Weather.reset()
	stats = {}
	var base: Dictionary = DB.cfg("start_stats", {})
	for s in STAT_IDS:
		stats[s] = {"level": int(base.get(s, 1)), "xp": 0}
	chars = {}
	for id in DB.characters:
		chars[id] = _make_char_state(str(id))
	chars["player"]["met"] = true
	for mid in DB.moves:
		if not DB.moves[mid].has("unlock"):
			unlocked_moves[mid] = true
	stamina_now = max_stamina()
	mana_now = max_mana()
	current_map = str(DB.cfg("start_map", "town"))
	var st: Array = DB.cfg("start_tile", [1, 1])
	player_tile = Vector2i(int(st[0]), int(st[1]))
	started = true
	_emit_all()


func _make_char_state(id: String) -> Dictionary:
	var def: Dictionary = DB.character(id)
	var rel: Dictionary = def.get("relationship", {})
	var inv := Inventory.new()
	inv.changed.connect(_on_inventory_changed)
	for item_id in def.get("inventory", {}):
		inv.add(str(item_id), int(def["inventory"][item_id]))
	return {
		"love": int(rel.get("start_love", 0)),
		"obedience": int(rel.get("start_obedience", 0)),
		"met": false,
		"equipped": def.get("equipped", {}).duplicate(),
		"presets": def.get("presets", {}).duplicate(true),
		"inventory": inv,
		"last_gift_day": -1,
		"last_talk_day": -1,
		"known_gifts": {},
		"favour": 0,        # earned with chores, spent asking favours
	}


func _on_inventory_changed() -> void:
	Events.inventory_changed.emit()
	queue_progress_check()


func _emit_all() -> void:
	Events.money_changed.emit(money)
	Events.stats_changed.emit()
	Events.inventory_changed.emit()
	Events.time_changed.emit(day, hour, minute)
	for id in chars:
		Events.appearance_changed.emit(id)


# --- Clock -------------------------------------------------------------------

func _process(delta: float) -> void:
	if not started or clock_paused:
		return
	_minute_acc += delta * float(DB.cfg("minutes_per_second", 1.0))
	while _minute_acc >= 1.0:
		_minute_acc -= 1.0
		_advance_minute()


func advance_minutes(n: int) -> void:
	for i in maxi(n, 0):
		_advance_minute()


func _advance_minute() -> void:
	minute += 1
	if minute >= 60:
		minute = 0
		hour += 1
		if hour >= 24:
			hour = 0
			day += 1
		change_mana(2.0)
		Events.hour_passed.emit(day, hour)
	Events.time_changed.emit(day, hour, minute)


## Sleeps until the next morning (wake_hour) and restores stamina and magic.
func sleep(wake_hour := 7) -> void:
	var minutes_left := (24 - hour) * 60 - minute + wake_hour * 60
	if hour < wake_hour:
		minutes_left = (wake_hour - hour) * 60 - minute
	advance_minutes(minutes_left)
	stamina_now = max_stamina()
	mana_now = max_mana()
	Events.stats_changed.emit()


func time_of_day() -> String:
	if hour < 5:
		return "Night"
	if hour < 11:
		return "Morning"
	if hour < 17:
		return "Afternoon"
	if hour < 21:
		return "Evening"
	return "Night"


# --- Flags -------------------------------------------------------------------

func has_flag(f: String) -> bool:
	return flags.has(f)


func set_flag(f: String) -> void:
	if flags.has(f):
		return
	flags[f] = true
	Events.flag_changed.emit(f)
	queue_progress_check()


func clear_flag(f: String) -> void:
	if flags.erase(f):
		Events.flag_changed.emit(f)
		queue_progress_check()


# --- Money -------------------------------------------------------------------

func add_money(delta: int) -> bool:
	if money + delta < 0:
		return false
	money += delta
	Events.money_changed.emit(money)
	queue_progress_check()
	return true


# --- Stats -------------------------------------------------------------------

func stat_level(id: String) -> int:
	return int(stats.get(id, {}).get("level", 0))


## Effective stat: trained level plus bonuses from worn clothing and gear.
func stat(id: String) -> int:
	return stat_level(id) + equipment_bonus("player", id)


func xp_needed(level: int) -> int:
	return 10 + level * 8


func add_stat_xp(id: String, amount: int) -> void:
	if not stats.has(id) or amount <= 0:
		return
	var s: Dictionary = stats[id]
	s["xp"] = int(s["xp"]) + amount
	while int(s["xp"]) >= xp_needed(int(s["level"])):
		s["xp"] = int(s["xp"]) - xp_needed(int(s["level"]))
		s["level"] = int(s["level"]) + 1
		Events.notify.emit("%s increased to %d!" % [DB.stat_name(id), int(s["level"])])
	Events.stats_changed.emit()
	queue_progress_check()


func add_stat_levels(id: String, levels: int) -> void:
	if not stats.has(id):
		return
	stats[id]["level"] = maxi(0, int(stats[id]["level"]) + levels)
	if levels > 0:
		Events.notify.emit("%s increased to %d!" % [DB.stat_name(id), int(stats[id]["level"])])
	Events.stats_changed.emit()
	queue_progress_check()


func max_stamina() -> float:
	return 40.0 + 10.0 * stat("stamina")


func max_mana() -> float:
	return 10.0 * stat("magical_energy")


func change_stamina(delta: float) -> void:
	stamina_now = clampf(stamina_now + delta, 0.0, max_stamina())
	Events.stats_changed.emit()


func change_mana(delta: float) -> void:
	mana_now = clampf(mana_now + delta, 0.0, max_mana())
	Events.stats_changed.emit()


# --- Characters & relationships ------------------------------------------------

func char_state(id: String) -> Dictionary:
	return chars.get(id, {})


func favour(id: String) -> int:
	return int(char_state(id).get("favour", 0))


func add_favour(id: String, n: int) -> void:
	if not chars.has(id):
		return
	chars[id]["favour"] = maxi(0, favour(id) + n)
	Events.relationship_changed.emit(id)


func chore_done_today(job_id: String) -> bool:
	return int(chores_done.get(job_id, -1)) == day


func meet(id: String) -> void:
	if chars.has(id) and not chars[id]["met"]:
		chars[id]["met"] = true
		set_flag("met_" + id)
		Events.relationship_changed.emit(id)


func love(id: String) -> int:
	return int(char_state(id).get("love", 0))


func obedience(id: String) -> int:
	return int(char_state(id).get("obedience", 0))


## scaled=true applies the character's personal gain/loss multipliers, which is
## how relationship difficulty differs between characters.
func change_love(id: String, delta: float, scaled := false) -> int:
	return _change_rel(id, "love", delta, scaled)


func change_obedience(id: String, delta: float, scaled := false) -> int:
	return _change_rel(id, "obedience", delta, scaled)


func _change_rel(id: String, key: String, delta: float, scaled: bool) -> int:
	if not chars.has(id) or id == "player":
		return 0
	var d := delta
	if scaled:
		var rel: Dictionary = DB.character(id).get("relationship", {})
		var mult_key := key + ("_gain" if delta >= 0.0 else "_loss")
		d *= float(rel.get(mult_key, 1.0))
	var before := int(chars[id][key])
	chars[id][key] = clampi(before + roundi(d), 0, 100)
	var changed := int(chars[id][key]) - before
	if changed != 0:
		Events.relationship_changed.emit(id)
		queue_progress_check()
	return changed


func tier_name(value: int, kind: String) -> String:
	var tiers: Array = DB.cfg(kind + "_tiers", [])
	var out := ""
	for t in tiers:
		if value >= int(t[0]):
			out = str(t[1])
	return out


func can_talk_bonus(id: String) -> bool:
	return int(char_state(id).get("last_talk_day", -1)) != day


func mark_talked(id: String) -> void:
	if chars.has(id):
		chars[id]["last_talk_day"] = day


## Picks the highest priority talk scene whose conditions are met.
func pick_talk_scene(id: String) -> String:
	var best := ""
	var best_p := -999999
	for entry in DB.character(id).get("talk", []):
		var sid := str(entry.get("scene", ""))
		if entry.get("once", false) and has_flag("seen_" + sid):
			continue
		if not Rules.check(entry.get("if", null)):
			continue
		var p := int(entry.get("priority", 0))
		if p > best_p:
			best_p = p
			best = sid
	return best


func give_gift(id: String, item_id: String) -> Dictionary:
	var def: Dictionary = DB.character(id)
	var it: Dictionary = DB.item(item_id)
	if not inventory.has(item_id):
		return {"ok": false, "text": "You don't have that."}
	if str(it.get("deliver_to", "")) == id:
		inventory.remove(item_id)
		Rules.apply(it.get("on_deliver", {}))
		return {"ok": true, "reaction": "delivery", "text": str(it.get("deliver_line", "Thank you, I've been expecting this!")), "love": 0}
	if str(it.get("category", "")) == "quest":
		return {"ok": false, "text": "That's not something to give away."}
	if int(chars[id]["last_gift_day"]) == day:
		return {"ok": false, "text": "%s has already received a gift today." % def.get("name", id)}
	var prefs: Dictionary = def.get("gifts", {})
	var reaction := "neutral"
	if item_id in prefs.get("loved", []):
		reaction = "loved"
	elif item_id in prefs.get("liked", []):
		reaction = "liked"
	elif item_id in prefs.get("disliked", []):
		reaction = "disliked"
	elif str(it.get("style", "")) != "" and str(it.get("style", "")) == str(def.get("dance", {}).get("favorite_clothing_style", "")):
		reaction = "liked"
	inventory.remove(item_id)
	# Clothing given as a gift becomes part of the character's wardrobe.
	if it.has("slot"):
		chars[id]["inventory"].add(item_id)
	chars[id]["last_gift_day"] = day
	chars[id]["known_gifts"][item_id] = reaction
	var base := float(DB.cfg("gift_love", {}).get(reaction, 1))
	var delta := change_love(id, base, true)
	var lines: Array = def.get("gift_lines", {}).get(reaction, ["Thank you."])
	return {"ok": true, "reaction": reaction, "text": str(lines.pick_random()), "love": delta}


# --- Clothing & equipment --------------------------------------------------------

func model_id(char_id: String) -> String:
	return str(DB.character(char_id).get("model", ""))


func model_of(char_id: String) -> Dictionary:
	return DB.models.get(model_id(char_id), {})


func slots_of(char_id: String) -> Array:
	return model_of(char_id).get("slots", [])


func equipped(char_id: String) -> Dictionary:
	return char_state(char_id).get("equipped", {})


## "" if the item can be worn by this character, otherwise the reason it can't.
func equip_check(char_id: String, item_id: String) -> String:
	var it: Dictionary = DB.item(item_id)
	if it.is_empty():
		return "Unknown item"
	var slot := str(it.get("slot", ""))
	if slot == "":
		return "%s can't be worn" % it.get("name", item_id)
	if not slot in slots_of(char_id):
		return "%s's body type has no %s slot" % [DB.char_name(char_id), slot]
	var fits: Array = it.get("fits", [])
	var model := model_id(char_id)
	var fit_group := str(model_of(char_id).get("fit", model))
	if not fits.is_empty() and not (model in fits or fit_group in fits):
		return "Doesn't fit %s (%s)" % [DB.char_name(char_id), model_of(char_id).get("race", model)]
	return ""


## Equips an item taken from source's inventory (defaults to the wearer).
## When the player dresses another character with their own item, the item
## is handed over to that character.
func equip(char_id: String, item_id: String, source_id := "") -> String:
	var source := char_id if source_id == "" else source_id
	var reason := equip_check(char_id, item_id)
	if reason != "":
		return reason
	var src_inv: Inventory = chars[source]["inventory"]
	if not src_inv.has(item_id):
		return "Not owned"
	var slot := str(DB.item(item_id)["slot"])
	var eq: Dictionary = chars[char_id]["equipped"]
	var prev := str(eq.get(slot, ""))
	src_inv.remove(item_id)
	if prev != "":
		chars[char_id]["inventory"].add(prev)
	eq[slot] = item_id
	_after_appearance_change(char_id)
	return ""


func unequip(char_id: String, slot: String) -> void:
	var eq: Dictionary = chars[char_id]["equipped"]
	if not eq.has(slot):
		return
	chars[char_id]["inventory"].add(str(eq[slot]))
	eq.erase(slot)
	_after_appearance_change(char_id)


func _after_appearance_change(char_id: String) -> void:
	Events.appearance_changed.emit(char_id)
	if char_id == "player":
		Events.stats_changed.emit()
	queue_progress_check()


func save_preset(char_id: String, preset_name: String) -> void:
	chars[char_id]["presets"][preset_name] = equipped(char_id).duplicate()
	Events.notify.emit("Saved outfit preset '%s'" % preset_name)


## Applies a preset using items the character owns. Returns missing item ids.
func apply_preset(char_id: String, preset_name: String) -> Array:
	var preset: Dictionary = chars[char_id]["presets"].get(preset_name, {})
	var missing: Array = []
	for slot in slots_of(char_id):
		var want := str(preset.get(slot, ""))
		var have := str(equipped(char_id).get(slot, ""))
		if want == have:
			continue
		if want == "":
			unequip(char_id, slot)
		elif chars[char_id]["inventory"].has(want):
			equip(char_id, want)
		else:
			missing.append(want)
	return missing


func equipment_bonus(char_id: String, key: String) -> int:
	var total := 0
	for slot in equipped(char_id):
		total += int(DB.item(str(equipped(char_id)[slot])).get("bonuses", {}).get(key, 0))
	return total


func style_count(char_id: String, style_id: String) -> int:
	var n := 0
	for slot in equipped(char_id):
		if str(DB.item(str(equipped(char_id)[slot])).get("style", "")) == style_id:
			n += 1
	return n


# --- Dance moves -----------------------------------------------------------------

func is_move_unlocked(id: String) -> bool:
	return unlocked_moves.has(id)


func unlock_move(id: String) -> void:
	if unlocked_moves.has(id) or not DB.moves.has(id):
		return
	unlocked_moves[id] = true
	Events.notify.emit("New dance movement learned: %s" % DB.move(id).get("name", id))
	Events.moves_unlocked.emit([id])


func check_move_unlocks() -> void:
	for mid in DB.moves:
		if unlocked_moves.has(mid):
			continue
		var cond = DB.moves[mid].get("unlock", null)
		if typeof(cond) == TYPE_DICTIONARY and Rules.check(cond):
			unlock_move(str(mid))


# --- Quests ----------------------------------------------------------------------

func start_quest(id: String) -> void:
	if quests.has(id) or not DB.quests.has(id):
		return
	quests[id] = {"stage": 0, "done": false}
	Events.notify.emit("New quest: %s" % DB.quests[id].get("title", id))
	Events.quest_updated.emit(id)
	queue_progress_check()


func quest_active(id: String) -> bool:
	return quests.has(id) and not quests[id]["done"]


func quest_done(id: String) -> bool:
	return quests.has(id) and quests[id]["done"]


func quest_stage(id: String) -> int:
	if not quests.has(id):
		return -1
	return int(quests[id]["stage"])


func advance_quest(id: String) -> void:
	if not quest_active(id):
		return
	var def: Dictionary = DB.quests[id]
	var stages: Array = def.get("stages", [])
	var stage_def: Dictionary = stages[int(quests[id]["stage"])]
	quests[id]["stage"] = int(quests[id]["stage"]) + 1
	Rules.apply(stage_def.get("on_complete", {}))
	if int(quests[id]["stage"]) >= stages.size():
		quests[id]["done"] = true
		Events.notify.emit("Quest complete: %s" % def.get("title", id))
		Rules.apply(def.get("rewards", {}))
	else:
		Events.notify.emit("Quest updated: %s" % def.get("title", id))
	Events.quest_updated.emit(id)


## Called (deferred) whenever state changes: advances quests whose current
## stage goal is now satisfied and unlocks dance moves.
func queue_progress_check() -> void:
	if _progress_pending or not started:
		return
	_progress_pending = true
	call_deferred("_do_progress_check")


func _do_progress_check() -> void:
	_progress_pending = false
	var guard := 0
	var progressed := true
	while progressed and guard < 32:
		progressed = false
		guard += 1
		for id in quests.keys():
			if not quest_active(id):
				continue
			var stages: Array = DB.quests[id].get("stages", [])
			var st: Dictionary = stages[int(quests[id]["stage"])]
			if st.get("manual", false):
				continue
			if Rules.check(st.get("goal", null)):
				advance_quest(id)
				progressed = true
	check_move_unlocks()


# --- Save / load -------------------------------------------------------------------

func to_save() -> Dictionary:
	var cs := {}
	for id in chars:
		var s: Dictionary = chars[id]
		cs[id] = {
			"love": s["love"], "obedience": s["obedience"], "met": s["met"],
			"equipped": s["equipped"], "presets": s["presets"],
			"inventory": s["inventory"].to_dict(),
			"last_gift_day": s["last_gift_day"], "last_talk_day": s["last_talk_day"],
			"known_gifts": s["known_gifts"], "favour": s["favour"],
		}
	return {
		"version": SAVE_VERSION, "money": money, "day": day, "hour": hour, "minute": minute,
		"flags": flags, "stats": stats, "stamina_now": stamina_now, "mana_now": mana_now,
		"chars": cs, "quests": quests, "unlocked_moves": unlocked_moves,
		"current_map": current_map, "player_tile": [player_tile.x, player_tile.y],
		"last_dance": last_dance, "chores_done": chores_done,
		"weather": Weather.to_dict(),
	}


func from_save(d: Dictionary) -> void:
	new_game()
	money = int(d.get("money", money))
	Weather.from_dict(d.get("weather", {}))
	day = int(d.get("day", 1))
	hour = int(d.get("hour", 8))
	minute = int(d.get("minute", 0))
	flags = d.get("flags", {})
	for s in d.get("stats", {}):
		if stats.has(s):
			stats[s] = {"level": int(d["stats"][s]["level"]), "xp": int(d["stats"][s]["xp"])}
	for id in d.get("chars", {}):
		if not chars.has(id):
			continue
		var src: Dictionary = d["chars"][id]
		var s: Dictionary = chars[id]
		s["love"] = int(src.get("love", 0))
		s["obedience"] = int(src.get("obedience", 0))
		s["met"] = bool(src.get("met", false))
		s["equipped"] = src.get("equipped", {})
		s["presets"] = src.get("presets", {})
		s["inventory"].from_dict(src.get("inventory", {}))
		s["last_gift_day"] = int(src.get("last_gift_day", -1))
		s["last_talk_day"] = int(src.get("last_talk_day", -1))
		s["known_gifts"] = src.get("known_gifts", {})
		s["favour"] = int(src.get("favour", 0))
	quests = {}
	for q in d.get("quests", {}):
		quests[q] = {"stage": int(d["quests"][q]["stage"]), "done": bool(d["quests"][q]["done"])}
	unlocked_moves = d.get("unlocked_moves", unlocked_moves)
	current_map = str(d.get("current_map", current_map))
	var pt: Array = d.get("player_tile", [player_tile.x, player_tile.y])
	player_tile = Vector2i(int(pt[0]), int(pt[1]))
	last_dance = d.get("last_dance", {})
	chores_done = d.get("chores_done", {})
	stamina_now = float(d.get("stamina_now", max_stamina()))
	mana_now = float(d.get("mana_now", max_mana()))
	_emit_all()


## Save slots: 0 = quick save (F5 / quick load F9), 1..SLOT_COUNT = manual slots.
## The old single save file is used as the quick slot if no slot file exists.
const SLOT_COUNT := 6
const LEGACY_SAVE := "user://savegame.json"


func slot_path(slot: int) -> String:
	return "user://save_%d.json" % slot


func _slot_file(slot: int) -> String:
	var p := slot_path(slot)
	if slot == 0 and not FileAccess.file_exists(p) and FileAccess.file_exists(LEGACY_SAVE):
		return LEGACY_SAVE
	return p


## Any slot (slot = -1) or one slot.
func has_save(slot := -1) -> bool:
	if slot >= 0:
		return FileAccess.file_exists(_slot_file(slot))
	for i in SLOT_COUNT + 1:
		if has_save(i):
			return true
	return false


## The most recently written slot, or -1.
func latest_slot() -> int:
	var best := -1
	var best_t := -1
	for i in SLOT_COUNT + 1:
		if has_save(i):
			var t := FileAccess.get_modified_time(_slot_file(i))
			if t > best_t:
				best_t = t
				best = i
	return best


## Summary of a slot for the save / load screen ({} when empty).
func slot_info(slot: int) -> Dictionary:
	if not has_save(slot):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(_slot_file(slot))) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {"corrupt": true}
	var d: Dictionary = json.data
	var meta: Dictionary = d.get("meta", {})
	var when := str(meta.get("saved_at", ""))
	if when == "":
		when = Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(_slot_file(slot)), true)
	return {
		"day": int(d.get("day", 1)), "hour": int(d.get("hour", 0)), "minute": int(d.get("minute", 0)),
		"map": str(d.get("current_map", "")), "money": int(d.get("money", 0)), "saved_at": when,
	}


func save_game(slot := 0) -> bool:
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f == null:
		return false
	var data := to_save()
	data["meta"] = {"saved_at": Time.get_datetime_string_from_system(false, true), "slot": slot}
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	Events.notify.emit("Game saved." if slot == 0 else "Saved to slot %d." % slot)
	return true


func delete_save(slot: int) -> void:
	var paths := [slot_path(slot)]
	if slot == 0:
		paths.append(LEGACY_SAVE)
	for p in paths:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## Loads a slot (default: the most recent one).
func load_game(slot := -1) -> bool:
	if slot < 0:
		slot = latest_slot()
	if slot < 0 or not has_save(slot):
		return false
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(_slot_file(slot))) != OK or typeof(json.data) != TYPE_DICTIONARY:
		Events.notify.emit("Save file is corrupted.")
		return false
	from_save(json.data)
	Events.game_loaded.emit()
	return true
