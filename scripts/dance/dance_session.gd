extends RefCounted
## Pure dance logic, independent from UI so it can be unit tested.
##
## A dance is a sequence of movement selections. Each movement:
##   * must pass requirements (stats, unlocks, relationship, clothing, stamina)
##   * is performed through a timing check -> grade perfect / good / miss
##   * scores appeal x grade x outfit bonus x flow bonus x expression
##   * moves Harmony (0-100), which decides the final rank D..S
##   * changes the partner's Love / Obedience according to their temperament
## The dance ends on a finisher, when max steps is reached, when stamina runs
## out, or when the player chooses to end it.

const RANKS := ["D", "C", "B", "A", "S"]
const GRADE_SCORE := {"perfect": 1.0, "good": 0.6, "miss": 0.1}
const GRADE_HARMONY := {"perfect": 16.0, "good": 6.0, "miss": -10.0}
const CATEGORY_ORDER := ["opener", "step", "turn", "lift", "expressive", "magic", "finisher"]

var partner := ""              # "" = solo performance in front of an audience
var style := ""
var venue := ""
var config: Dictionary = {}
var steps: Array = []
var max_steps := 6
var total_score := 0.0
var harmony := 20.0
var love_gain := 0.0
var obedience_gain := 0.0
var xp: Dictionary = {}
var ended := false
var talked := false
var style_changes := 0


func setup(cfg: Dictionary) -> void:
	config = cfg
	partner = str(cfg.get("partner", ""))
	venue = str(cfg.get("venue", Game.current_map))
	var dance_cfg: Dictionary = DB.cfg("dance", {})
	max_steps = int(cfg.get("max_steps", dance_cfg.get("max_steps", 6)))
	harmony = float(dance_cfg.get("start_harmony", 20))
	style = str(cfg.get("style", ""))
	if style == "" and partner != "":
		style = str(DB.character(partner).get("dance", {}).get("favorite_style", ""))
	if style == "" or not available_styles().has(style):
		var av := available_styles()
		style = str(av[0]) if not av.is_empty() else "ballroom"


## Styles that have at least one unlocked move and whose condition is met.
func available_styles() -> Array:
	var out: Array = []
	for sid in DB.dance_styles:
		if not Rules.check(DB.dance_styles[sid].get("if", null)):
			continue
		for mid in DB.moves:
			if str(DB.moves[mid].get("style", "")) == sid and Game.is_move_unlocked(mid):
				out.append(sid)
				break
	return out


## All moves of the current style (locked ones too, so the UI can show hints).
func moves_for_style() -> Array:
	var out: Array = []
	for mid in DB.moves:
		if str(DB.moves[mid].get("style", "")) == style:
			if not Game.is_move_unlocked(mid) and DB.moves[mid].get("secret", false):
				continue
			out.append(mid)
	out.sort_custom(func(a, b):
		var ca := CATEGORY_ORDER.find(str(DB.move(a).get("category", "step")))
		var cb := CATEGORY_ORDER.find(str(DB.move(b).get("category", "step")))
		if ca != cb:
			return ca < cb
		return int(DB.move(a).get("difficulty", 1)) < int(DB.move(b).get("difficulty", 1))
	)
	return out


## "" if the move can be performed now, otherwise a readable reason.
func check_move(id: String) -> String:
	var m: Dictionary = DB.move(id)
	if ended:
		return "The dance is over."
	if m.is_empty():
		return "Unknown move"
	if not Game.is_move_unlocked(id):
		var hint := str(m.get("unlock_hint", ""))
		return "Not learned yet." + (" " + hint if hint != "" else "")
	for s in m.get("req", {}):
		if Game.stat(str(s)) < int(m["req"][s]):
			return "Requires %s %d (you have %d)" % [DB.stat_name(str(s)), int(m["req"][s]), Game.stat(str(s))]
	if partner == "" and not m.get("solo", false):
		return "Needs a partner."
	if partner != "" and m.get("solo_only", false):
		return "Only for solo performances."
	var allowed: Array = m.get("partners", [])
	if partner != "" and not allowed.is_empty() and not partner in allowed:
		return "Only possible with %s." % ", ".join(allowed.map(func(c): return DB.char_name(str(c))))
	if partner != "":
		var rel: Dictionary = m.get("rel_req", {})
		if Game.love(partner) < int(rel.get("love", 0)):
			return "%s doesn't trust you enough for this yet (Love %d)." % [DB.char_name(partner), int(rel["love"])]
		if Game.obedience(partner) < int(rel.get("obedience", 0)):
			return "%s won't follow this lead yet (Obedience %d)." % [DB.char_name(partner), int(rel["obedience"])]
	var wear: Dictionary = m.get("requires_clothing", {})
	if not wear.is_empty() and Game.style_count("player", str(wear.get("style", ""))) < int(wear.get("min", 1)):
		return "Requires wearing %d %s item(s)." % [int(wear.get("min", 1)), str(wear.get("style", "")).capitalize()]
	if not Rules.check(m.get("requires", null)):
		return Rules.explain(m.get("requires", null))
	if str(m.get("category", "")) == "finisher" and steps.size() < 2:
		return "Build up the dance first (at least 2 movements)."
	if Game.stamina_now < float(m.get("stamina", 0)):
		return "Too exhausted (needs %d stamina)." % int(m.get("stamina", 0))
	if Game.mana_now < float(m.get("mana", 0)):
		return "Not enough magical energy (needs %d)." % int(m.get("mana", 0))
	return ""


## Parameters for the timing check. Rhythm widens the target zone, difficulty
## and the partner's tempo shrink it and speed up the marker.
func timing_params(id: String) -> Dictionary:
	var m: Dictionary = DB.move(id)
	var diff := float(m.get("difficulty", 1))
	var req_tech := float(m.get("req", {}).get("technique", 0))
	var tempo := float(DB.character(partner).get("dance", {}).get("tempo", 0)) if partner != "" else 0.0
	var zone := 0.26 - diff * 0.035 + Game.stat("rhythm") * 0.012 + (Game.stat("technique") - req_tech) * 0.006
	zone = clampf(zone, 0.07, 0.4)
	return {
		"zone": zone,
		"perfect": zone * 0.35,
		"center": randf_range(0.25, 0.75),
		"speed": 0.55 + diff * 0.17 + tempo * 0.1,
	}


static func grade_for(offset: float, params: Dictionary) -> String:
	var off := absf(offset)
	if off <= float(params["perfect"]) * 0.5:
		return "perfect"
	if off <= float(params["zone"]) * 0.5:
		return "good"
	return "miss"


## Outfit bonus from both dancers' clothing: +5% per item made for this dance
## style, +4% per item matching the movement's clothing styles (max +45%).
func outfit_bonus(id: String) -> float:
	var m: Dictionary = DB.move(id)
	var b := 0.0
	var styles: Array = m.get("clothing_styles", DB.style(style).get("clothing_styles", []))
	for who in ["player", partner]:
		if who == "":
			continue
		for slot in Game.equipped(who):
			var it: Dictionary = DB.item(str(Game.equipped(who)[slot]))
			if style in it.get("dance_compat", []):
				b += 0.05
			if str(it.get("style", "")) in styles:
				b += 0.04
	return minf(b, 0.45)


func flow_mult(id: String) -> float:
	var m: Dictionary = DB.move(id)
	var cat := str(m.get("category", "step"))
	if steps.is_empty():
		return 1.1 if cat == "opener" else 0.9
	var prev: Dictionary = steps[steps.size() - 1]
	if str(prev["move"]) == id:
		return 0.6
	if str(prev["category"]) in m.get("flows_from", []):
		return 1.2
	return 1.0


func perform(id: String, offset: float, params: Dictionary) -> Dictionary:
	var m: Dictionary = DB.move(id)
	var grade := grade_for(offset, params)
	Game.change_stamina(-float(m.get("stamina", 0)))
	Game.change_mana(-float(m.get("mana", 0)))
	var flow := flow_mult(id)
	var outfit := outfit_bonus(id)
	var score := float(m.get("appeal", 10)) * float(GRADE_SCORE[grade]) * (1.0 + outfit) * flow * (1.0 + Game.stat("expression") * 0.04)
	total_score += score
	var dh := float(GRADE_HARMONY[grade])
	if dh > 0.0:
		dh *= flow * (1.0 + outfit * 0.5)
	if str(m.get("category", "")) == "finisher" and grade == "perfect":
		dh += 10.0
	harmony = clampf(harmony + dh, 0.0, 100.0)

	var lg := 0.0
	var og := 0.0
	if partner != "":
		var pd: Dictionary = DB.character(partner).get("dance", {})
		var temper: Dictionary = pd.get("temperament", {"perfect": 1.0, "good": 0.6, "miss": -0.3})
		var t := float(temper.get(grade, 0.0))
		var pref := 1.0
		if str(pd.get("favorite_style", "")) == style:
			pref *= 1.3
		if id in pd.get("favorite_moves", []):
			pref *= 1.5
		if id in pd.get("disliked_moves", []):
			t = -absf(t) - 0.5
		var fav_cloth := str(pd.get("favorite_clothing_style", ""))
		if fav_cloth != "":
			pref += 0.1 * Game.style_count(partner, fav_cloth) + 0.05 * Game.style_count("player", fav_cloth)
		lg = float(m.get("love", 1)) * t * pref
		og = float(m.get("obedience", 0)) * (t if t > 0.0 else t * 0.5)
		love_gain += lg
		obedience_gain += og

	_xp("rhythm", 1 + (2 if grade == "perfect" else 0))
	_xp("technique", int(m.get("difficulty", 1)))
	if grade != "miss":
		_xp("expression", 1)
	if float(m.get("mana", 0)) > 0.0:
		_xp("resonance", 2)
		_xp("control", 1)
	if partner == "":
		_xp("charisma", 1)

	var step := {
		"move": id, "name": str(m.get("name", id)), "grade": grade, "score": score,
		"category": str(m.get("category", "step")), "flow": flow, "outfit": outfit,
		"love": lg, "obedience": og, "reaction": reaction_for(id, grade),
	}
	steps.append(step)
	if str(m.get("category", "")) == "finisher" or steps.size() >= max_steps or Game.stamina_now <= 0.0:
		ended = true
	return step


func _xp(stat_id: String, n: int) -> void:
	xp[stat_id] = int(xp.get(stat_id, 0)) + n


## Reaction line priority: character's per-move line > character's line for
## the grade > the move's own line > the crowd (solo) > generic.
func reaction_for(id: String, grade: String) -> String:
	var pool: Array = []
	if partner != "":
		var pd: Dictionary = DB.character(partner).get("dance", {})
		pool = pd.get("move_reactions", {}).get(id, {}).get(grade, [])
		if pool.is_empty():
			pool = pd.get("reactions", {}).get(grade, [])
	if pool.is_empty():
		pool = DB.move(id).get("reactions", {}).get(grade, [])
	if pool.is_empty() and partner == "":
		pool = DB.cfg("dance", {}).get("crowd_reactions", {}).get(grade, [])
	if pool.is_empty():
		pool = ["..."]
	return str(pool.pick_random()).replace("{player}", str(DB.cfg("player_name", "You")))


func change_style(new_style: String) -> void:
	if new_style == style:
		return
	style = new_style
	style_changes += 1
	harmony = clampf(harmony - 4.0, 0.0, 100.0)


## Talking mid-dance: a line from the partner, once per dance it warms them up.
func talk() -> String:
	if partner == "":
		return str(["The crowd claps along.", "Someone whistles from the back.", "You catch your breath and wave at the audience."].pick_random())
	var lines: Array = DB.character(partner).get("dance", {}).get("talk_lines", ["..."])
	if not talked:
		talked = true
		love_gain += 1.0
	return str(lines.pick_random())


func rank() -> String:
	var value := harmony
	if steps.size() < 3:
		value = minf(value, 45.0)
	if value >= 85.0:
		return "S"
	if value >= 70.0:
		return "A"
	if value >= 50.0:
		return "B"
	if value >= 30.0:
		return "C"
	return "D"


## Applies all results to the game state and returns a summary for the UI.
func finish() -> Dictionary:
	ended = true
	var r := rank()
	var ri := RANKS.find(r)
	var summary := {"rank": r, "score": int(total_score), "steps": steps.size(), "partner": partner, "style": style, "love": 0, "obedience": 0, "xp": xp, "venue": venue}
	if partner != "" and not steps.is_empty():
		var rank_bonus: float = [-2.0, 0.0, 1.0, 2.0, 4.0][ri]
		summary["love"] = Game.change_love(partner, love_gain + rank_bonus, true)
		summary["obedience"] = Game.change_obedience(partner, obedience_gain, true)
	for s in xp:
		Game.add_stat_xp(str(s), int(xp[s]))
	if not steps.is_empty():
		Game.set_flag("danced_" + style)
		if partner != "":
			Game.set_flag("danced_with_" + partner)
		for i in ri + 1:
			var letter: String = RANKS[i]
			Game.set_flag("danced_%s_%s" % [style, letter])
			Game.set_flag("danced_at_%s_%s" % [venue, letter])
			if partner != "":
				Game.set_flag("danced_with_%s_%s_%s" % [partner, style, letter])
	Game.last_dance = {"partner": partner, "style": style, "rank": r, "venue": venue, "score": int(total_score), "day": Game.day}
	Game.advance_minutes(20 + steps.size() * 5)
	Game.queue_progress_check()
	return summary
