extends Node
## Content database. Every piece of game content (characters, items, clothing,
## dance moves, maps, scenes, quests, jobs, shops, enemies) lives in JSON under
## res://data so new content can be added without touching code.

const DATA_DIR := "res://data/"

var config: Dictionary = {}
var tiles: Dictionary = {}
var terrain: Dictionary = {}
var buildings: Dictionary = {}   # map id -> [building sprite entries]
var props: Dictionary = {}       # generated tree / lamp sprites (props.json)
var vegetation: Dictionary = {}
var interiors: Dictionary = {}   # generated furniture / floor / wall sprites (interiors.json + interior_pack.json)
var expressions: Dictionary = {}  # standard expression codes, fallbacks and aliases (expressions.json)
var icon_library: Dictionary = {} # generated icons (icon_library.json): items, hud, library
var weather: Dictionary = {}
var models: Dictionary = {}
var characters: Dictionary = {}
var items: Dictionary = {}
var dance_styles: Dictionary = {}
var moves: Dictionary = {}
var scenes: Dictionary = {}
var quests: Dictionary = {}
var jobs: Dictionary = {}
var shops: Dictionary = {}
var enemies: Dictionary = {}
var destinations: Dictionary = {}
var maps: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	config = _load_json("config.json")
	tiles = _load_json("tiles.json")
	terrain = _load_json("terrain.json")
	props = _load_json("props.json") if FileAccess.file_exists(DATA_DIR + "props.json") else {}
	vegetation = _load_json("vegetation.json")
	interiors = _load_json("interiors.json") if FileAccess.file_exists(DATA_DIR + "interiors.json") else {}
	# Decorations from the IsometricSetup pack (tools/blender/build_interior_pack.py).
	if FileAccess.file_exists(DATA_DIR + "interior_pack.json"):
		if not interiors.has("furniture"):
			interiors["furniture"] = {}
		interiors["furniture"].merge(_load_json("interior_pack.json").get("furniture", {}))
	# Procedural home furniture (tools/blender/build_house_furniture.py).
	if FileAccess.file_exists(DATA_DIR + "house_furniture.json"):
		if not interiors.has("furniture"):
			interiors["furniture"] = {}
		interiors["furniture"].merge(_load_json("house_furniture.json").get("furniture", {}))
	expressions = _load_json("expressions.json") if FileAccess.file_exists(DATA_DIR + "expressions.json") else {}
	icon_library = _load_json("icon_library.json") if FileAccess.file_exists(DATA_DIR + "icon_library.json") else {}
	weather = _load_json("weather.json")
	buildings = _load_json("buildings.json") if FileAccess.file_exists(DATA_DIR + "buildings.json") else {}
	models = _load_json("models.json")
	characters = _load_json("characters.json")
	items = _load_json("items.json")
	var dance := _load_json("dances.json")
	dance_styles = dance.get("styles", {})
	moves = dance.get("moves", {})
	quests = _load_json("quests.json")
	jobs = _load_json("jobs.json")
	shops = _load_json("shops.json")
	enemies = _load_json("enemies.json")
	destinations = _load_json("destinations.json")
	scenes = _load_dir("scenes", false)
	maps = _load_dir("maps", true)
	for problem in validate():
		push_warning("DB: " + problem)


# --- Accessors ---------------------------------------------------------------

func item(id: String) -> Dictionary:
	return items.get(id, {})

func character(id: String) -> Dictionary:
	return characters.get(id, {})

func move(id: String) -> Dictionary:
	return moves.get(id, {})

func style(id: String) -> Dictionary:
	return dance_styles.get(id, {})

func map(id: String) -> Dictionary:
	return maps.get(id, {})

func scene(id: String) -> Dictionary:
	return scenes.get(id, {})

func tile(id: String) -> Dictionary:
	return tiles.get(id, {})


## Image for a tile: its own "texture", or one variant of its generated set
## ("interior": set id in interiors.json), picked per cell so it doesn't repeat.
func tile_texture(id: String, cell := Vector2i.ZERO) -> String:
	var def: Dictionary = tile(id)
	if def.has("texture"):
		return str(def["texture"])
	var set_id := str(def.get("interior", ""))
	if set_id == "":
		return ""
	var vs = interiors.get("tiles", {}).get(set_id, [])
	if typeof(vs) != TYPE_ARRAY or vs.is_empty():
		return ""
	return str(vs[absi(hash(cell)) % vs.size()])

func cfg(key: String, default_value = null):
	return config.get(key, default_value)

func stat_name(id: String) -> String:
	return str(config.get("stat_names", {}).get(id, id.capitalize()))

func char_name(id: String) -> String:
	if id == "narrator" or id == "":
		return ""
	return str(character(id).get("name", id.capitalize()))


# --- Loading -----------------------------------------------------------------

func _load_json(rel: String) -> Dictionary:
	var path := DATA_DIR + rel
	if not FileAccess.file_exists(path):
		push_error("DB: missing data file %s" % path)
		return {}
	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("DB: %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		push_error("DB: %s must contain a JSON object" % path)
		return {}
	return json.data


## Loads every .json in a folder. If keyed_by_id, each file is one entry keyed by
## its "id" field; otherwise each file is a dictionary that gets merged in.
func _load_dir(folder: String, keyed_by_id: bool) -> Dictionary:
	var out := {}
	var dir_path := DATA_DIR + folder
	for file in DirAccess.get_files_at(dir_path):
		if not file.ends_with(".json"):
			continue
		var data := _load_json(folder + "/" + file)
		if keyed_by_id:
			var id := str(data.get("id", file.get_basename()))
			out[id] = data
		else:
			out.merge(data, true)
	return out


# --- Validation --------------------------------------------------------------

## Returns a list of human readable problems with the content. Used at startup
## and by the automated tests so broken references are caught early.
func validate() -> Array:
	var problems: Array = []
	for cid in characters:
		var c: Dictionary = characters[cid]
		if not models.has(str(c.get("model", ""))):
			problems.append("character %s uses unknown model %s" % [cid, c.get("model")])
		for iid in c.get("inventory", {}):
			if not items.has(iid):
				problems.append("character %s inventory has unknown item %s" % [cid, iid])
		for slot in c.get("equipped", {}):
			var iid: String = str(c["equipped"][slot])
			if not items.has(iid):
				problems.append("character %s wears unknown item %s" % [cid, iid])
			elif str(items[iid].get("slot", "")) != slot:
				problems.append("character %s wears %s in wrong slot %s" % [cid, iid, slot])
		for entry in c.get("routine", []):
			var m := str(entry.get("map", ""))
			if m != "" and not maps.has(m):
				problems.append("character %s routine uses unknown map %s" % [cid, m])
		for t in c.get("talk", []):
			if not scenes.has(str(t.get("scene", ""))):
				problems.append("character %s talk uses unknown scene %s" % [cid, t.get("scene")])
	for mid in moves:
		var mv: Dictionary = moves[mid]
		if not dance_styles.has(str(mv.get("style", ""))):
			problems.append("move %s uses unknown style %s" % [mid, mv.get("style")])
	for sid in shops:
		for iid in shops[sid].get("stock", {}):
			if not items.has(iid):
				problems.append("shop %s sells unknown item %s" % [sid, iid])
	var tkinds: Dictionary = terrain.get("kinds", {})
	if tkinds.size() > 15:
		problems.append("terrain.json has %d kinds (max 15)" % tkinds.size())
	for kid in tkinds:
		if (tkinds[kid].get("palette", []) as Array).size() != 6:
			problems.append("terrain kind %s needs 6 palette colors" % kid)
		if not str(tkinds[kid].get("type", "grass")) in ["grass", "dirt", "water"]:
			problems.append("terrain kind %s has unknown type %s" % [kid, tkinds[kid].get("type")])
	for tid in tiles:
		if tiles[tid].has("terrain") and not tkinds.has(str(tiles[tid]["terrain"])):
			problems.append("tile %s uses unknown terrain %s" % [tid, tiles[tid]["terrain"]])
	for mid in buildings:
		if mid.begins_with("_"):
			continue
		if not maps.has(mid):
			problems.append("buildings.json lists unknown map %s" % mid)
			continue
		for b in buildings[mid]:
			if not tiles.has(str(b.get("tile", ""))):
				problems.append("building %s uses unknown tile %s" % [b.get("id"), b.get("tile")])
	for mid in maps:
		var m: Dictionary = maps[mid]
		for road in m.get("roads", []):
			if not tiles.has(str(road.get("tile", "path"))):
				problems.append("map %s road uses unknown tile %s" % [mid, road.get("tile")])
			for pt in road.get("points", []):
				if pt is String and not m.get("objects", []).any(func(o): return str(o.get("id", "")) == pt):
					problems.append("map %s road point %s is not an object id" % [mid, pt])
		if m.has("rows"):
			var rows: Array = m["rows"]
			var width := str(rows[0]).length()
			for i in rows.size():
				if str(rows[i]).length() != width:
					problems.append("map %s row %d has width %d (expected %d)" % [mid, i, str(rows[i]).length(), width])
			for ch in m.get("legend", {}):
				if not tiles.has(str(m["legend"][ch])):
					problems.append("map %s legend uses unknown tile %s" % [mid, m["legend"][ch]])
		for o in m.get("objects", []):
			var t := str(o.get("type", ""))
			if (t == "door" or t == "exit") and not maps.has(str(o.get("target", ""))):
				problems.append("map %s object %s targets unknown map %s" % [mid, o.get("id"), o.get("target")])
			if o.has("furniture") and not interiors.is_empty() and not interiors.get("furniture", {}).has(str(o["furniture"])):
				problems.append("map %s object %s uses unknown furniture %s" % [mid, o.get("id"), o["furniture"]])
			if t == "shop" and not shops.has(str(o.get("shop", ""))):
				problems.append("map %s object %s uses unknown shop %s" % [mid, o.get("id"), o.get("shop")])
			if t == "job":
				for j in o.get("jobs", []):
					if not jobs.has(str(j)):
						problems.append("map %s object %s uses unknown job %s" % [mid, o.get("id"), j])
			if t == "pickup" and not items.has(str(o.get("item", ""))):
				problems.append("map %s pickup %s gives unknown item %s" % [mid, o.get("id"), o.get("item")])
		for e in m.get("enemies", []):
			if not enemies.has(str(e.get("type", ""))):
				problems.append("map %s uses unknown enemy %s" % [mid, e.get("type")])
	for scid in scenes:
		var labels := {}
		var steps: Array = scenes[scid].get("steps", [])
		for s in steps:
			if s.has("label"):
				labels[s["label"]] = true
		for s in steps:
			if s.has("goto") and not labels.has(s["goto"]):
				problems.append("scene %s jumps to unknown label %s" % [scid, s["goto"]])
			if s.has("say"):
				var who := str(s["say"])
				if who != "narrator" and not characters.has(who):
					problems.append("scene %s has unknown speaker %s" % [scid, who])
			if s.has("face") and str(s["face"]) != "default":
				var fid := str(s.get("show", s.get("say", s.get("who", ""))))
				if not character(fid).get("expressions", {}).has(str(s["face"])):
					problems.append("scene %s uses unknown expression %s for %s" % [scid, s["face"], fid])
			if s.has("choice"):
				for c in s["choice"]:
					if c.has("goto") and not labels.has(c["goto"]):
						problems.append("scene %s choice jumps to unknown label %s" % [scid, c["goto"]])
	for qid in quests:
		if quests[qid].get("stages", []).is_empty():
			problems.append("quest %s has no stages" % qid)
	return problems
