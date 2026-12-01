extends Node
## Data-driven conditions and effects. Scenes, quests, jobs, map objects,
## dance moves and characters all describe their requirements and outcomes as
## small dictionaries interpreted here. See docs/DATA_REFERENCE.md.

const RANKS := ["D", "C", "B", "A", "S"]


# --- Conditions --------------------------------------------------------------

func check(cond) -> bool:
	if cond == null:
		return true
	if typeof(cond) == TYPE_BOOL:
		return cond
	if typeof(cond) != TYPE_DICTIONARY:
		return true
	for key in cond:
		if not _check_one(str(key), cond[key]):
			return false
	return true


func _check_one(key: String, v) -> bool:
	match key:
		"hint":
			return true
		"flag":
			for f in _arr(v):
				if not Game.has_flag(str(f)):
					return false
			return true
		"not_flag":
			for f in _arr(v):
				if Game.has_flag(str(f)):
					return false
			return true
		"love":
			for c in v:
				if Game.love(str(c)) < int(v[c]):
					return false
			return true
		"obedience":
			for c in v:
				if Game.obedience(str(c)) < int(v[c]):
					return false
			return true
		"stat":
			for s in v:
				if Game.stat(str(s)) < int(v[s]):
					return false
			return true
		"money":
			return Game.money >= int(v)
		"item":
			for id in v:
				if Game.inventory.count(str(id)) < int(v[id]):
					return false
			return true
		"quest_active":
			return Game.quest_active(str(v))
		"quest_done":
			return Game.quest_done(str(v))
		"quest_stage":
			for q in v:
				if Game.quest_stage(str(q)) != int(v[q]):
					return false
			return true
		"hour":
			return hour_in(Game.hour, int(v[0]), int(v[1]))
		"day_min":
			return Game.day >= int(v)
		"day_mod":
			return Game.day % int(v[0]) == int(v[1])
		"met":
			return Game.char_state(str(v)).get("met", false)
		"map":
			return Game.current_map == str(v)
		"dance_rank":
			return Game.last_dance.has("rank") and RANKS.find(str(Game.last_dance["rank"])) >= RANKS.find(str(v))
		"wearing_style":
			var who := str(v.get("char", "player"))
			return Game.style_count(who, str(v.get("style", ""))) >= int(v.get("min", 1))
		"any":
			for c in v:
				if check(c):
					return true
			return false
		"all":
			for c in v:
				if not check(c):
					return false
			return true
		"not":
			return not check(v)
		_:
			push_warning("Rules: unknown condition '%s'" % key)
			return true


## Human readable reason for the first failing part of a condition.
func explain(cond) -> String:
	if cond == null or typeof(cond) != TYPE_DICTIONARY:
		return ""
	if cond.has("hint") and not check(cond):
		return str(cond["hint"])
	for key in cond:
		var v = cond[key]
		if _check_one(str(key), v):
			continue
		match str(key):
			"love":
				for c in v:
					if Game.love(str(c)) < int(v[c]):
						return "Requires Love %d with %s" % [int(v[c]), DB.char_name(str(c))]
			"obedience":
				for c in v:
					if Game.obedience(str(c)) < int(v[c]):
						return "Requires Obedience %d with %s" % [int(v[c]), DB.char_name(str(c))]
			"stat":
				for s in v:
					if Game.stat(str(s)) < int(v[s]):
						return "Requires %s %d" % [DB.stat_name(str(s)), int(v[s])]
			"money":
				return "Requires %d coins" % int(v)
			"item":
				for id in v:
					if Game.inventory.count(str(id)) < int(v[id]):
						return "Requires %dx %s" % [int(v[id]), DB.item(str(id)).get("name", id)]
			"hour":
				return "Only between %02d:00 and %02d:00" % [int(v[0]), int(v[1])]
			"wearing_style":
				return "Requires wearing %d %s item(s)" % [int(v.get("min", 1)), str(v.get("style", "")).capitalize()]
			"dance_rank":
				return "Requires a dance rank of %s or better" % str(v)
			_:
				return "Not available yet"
	return ""


static func hour_in(h: int, a: int, b: int) -> bool:
	if a == b:
		return true
	if a < b:
		return h >= a and h < b
	return h >= a or h < b


# --- Effects -----------------------------------------------------------------

func apply(effects) -> void:
	if effects == null or typeof(effects) != TYPE_DICTIONARY:
		return
	for key in effects:
		var v = effects[key]
		match str(key):
			"love":
				for c in v:
					Game.change_love(str(c), float(v[c]))
			"obedience":
				for c in v:
					Game.change_obedience(str(c), float(v[c]))
			"money":
				Game.add_money(int(v))
			"favour":
				for c in v:
					Game.add_favour(str(c), int(v[c]))
			"weather":
				Weather.set_weather(str(v))
			"give_item":
				for id in v:
					var n := Game.inventory.add(str(id), int(v[id]))
					if n > 0:
						Events.notify.emit("Received %s x%d" % [DB.item(str(id)).get("name", id), n])
			"take_item":
				for id in v:
					Game.inventory.remove(str(id), int(v[id]))
			"set_flag":
				for f in _arr(v):
					Game.set_flag(str(f))
			"clear_flag":
				for f in _arr(v):
					Game.clear_flag(str(f))
			"meet":
				for c in _arr(v):
					Game.meet(str(c))
			"stat_xp":
				for s in v:
					Game.add_stat_xp(str(s), int(v[s]))
			"stat":
				for s in v:
					Game.add_stat_levels(str(s), int(v[s]))
			"stamina":
				Game.change_stamina(float(v))
			"mana":
				Game.change_mana(float(v))
			"time":
				Game.advance_minutes(int(float(v) * 60.0))
			"start_quest":
				for q in _arr(v):
					Game.start_quest(str(q))
			"advance_quest":
				for q in _arr(v):
					Game.advance_quest(str(q))
			"unlock_move":
				for m in _arr(v):
					Game.unlock_move(str(m))
			"notify":
				Events.notify.emit(str(v))
			"scene":
				Events.scene_requested.emit(str(v))
			"dance":
				Events.dance_requested.emit(v)
			"warp":
				Events.warp_requested.emit(str(v.get("map")), int(v.get("x", 0)), int(v.get("y", 0)))
			"equip":
				for c in v:
					for item_id in _arr(v[c]):
						if not Game.char_state(str(c))["inventory"].has(str(item_id)):
							Game.char_state(str(c))["inventory"].add(str(item_id))
						Game.equip(str(c), str(item_id))
			_:
				push_warning("Rules: unknown effect '%s'" % key)
	Game.queue_progress_check()


static func _arr(v) -> Array:
	if typeof(v) == TYPE_ARRAY:
		return v
	return [v]
