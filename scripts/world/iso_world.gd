extends Node2D
## Isometric exploration mode. Loads a map from data, builds the tile grid and
## path-finding, spawns objects / NPCs (from their daily routines) / enemies,
## and handles movement, interaction and rhythm magic (Resonance Pulse).
##
## The world never opens UI itself: it emits interact_* signals that the main
## controller turns into menus, scenes and dances.

const Iso = preload("res://scripts/world/iso.gd")
const Actor = preload("res://scripts/world/actor.gd")
const Block = preload("res://scripts/world/block.gd")
const MapObject = preload("res://scripts/world/map_object.gd")
const Ground = preload("res://scripts/world/ground_layer.gd")
const RoadGen = preload("res://scripts/world/road_gen.gd")
const BuildingStrip = preload("res://scripts/world/building_strip.gd")
const Props = preload("res://scripts/world/props.gd")
const PropSprite = preload("res://scripts/world/prop_sprite.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")

signal interact_npc(char_id: String)
signal interact_object(obj: Dictionary)
signal hover_changed(text: String)
signal player_fainted

var map_id := ""
var map_def: Dictionary = {}
var w := 0
var h := 0
var grid: Array = []
var base_solid: Dictionary = {}
var astar := AStarGrid2D.new()
var restored := false
var building_mats: Array = []     # ShaderMaterials of pre-rendered buildings (night glow)
var building_tops: Array = []     # [{rect: Rect2i footprint, top: float screen y}]
## Pre-rendered buildings on this map: {mat, img (hit test), top_left, size, rect,
## door (Vector2i or null), name, label_ids, fade}
var buildings_live: Array = []
var hover_building := -1
var prop_plan: Dictionary = {}     # trees and lamps of this map (props.gd)

var ground: Node2D
var rugs: Node2D            # flat furniture (rugs): on the floor, under everyone
var under: Node2D
var sort_root: Node2D
var overlay: Node2D
var camera: Camera2D
var tint: CanvasModulate
var player: Actor
var npcs: Dictionary = {}
var enemies: Array = []
var objects: Array = []

var pending = null            # Actor or MapObject the player is walking to
var hover_tile := Vector2i(-9999, -9999)
var ward_time := 0.0
var hurt_cd := 0.0
var wander_t := 2.0
var pulses: Array = []
var floaters: Array = []      # floating combat / info text
var triggered_areas: Dictionary = {}
var last_step_tile := Vector2i.ZERO    # where the player stood before the current step

## Activities behind a closed door: the room's door is locked while one runs.
const PRIVATE_ACTIVITIES := ["sleep", "bathing", "washing up", "getting ready"]


func _ready() -> void:
	ground = Ground.new()
	add_child(ground)
	rugs = Node2D.new()
	add_child(rugs)
	under = Node2D.new()
	under.draw.connect(_draw_under)
	add_child(under)
	sort_root = Node2D.new()
	sort_root.y_sort_enabled = true
	add_child(sort_root)
	overlay = Node2D.new()
	UI.pixel(overlay)
	overlay.z_index = 50
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	camera = Camera2D.new()
	camera.zoom = Vector2(1.3, 1.3)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	add_child(camera)
	tint = CanvasModulate.new()
	add_child(tint)
	Events.hour_passed.connect(_on_hour_passed)
	Events.appearance_changed.connect(_on_appearance_changed)
	Events.flag_changed.connect(_on_flag_changed)


# --- Map loading ---------------------------------------------------------------

func load_map(id: String, at: Vector2i) -> void:
	var def: Dictionary = DB.map(id)
	if def.is_empty():
		push_error("World: unknown map %s" % id)
		return
	map_id = id
	map_def = def
	Game.current_map = id
	pending = null
	pulses.clear()
	floaters.clear()
	triggered_areas.clear()
	for c in sort_root.get_children():
		c.queue_free()
	for c in rugs.get_children():
		c.queue_free()
	npcs.clear()
	enemies.clear()
	objects.clear()

	restored = def.has("restored_if") and Rules.check(def["restored_if"])
	grid = _build_grid(def)
	h = grid.size()
	w = (grid[0] as Array).size() if h > 0 else 0
	prop_plan = {} if def.get("indoor", false) else Props.plan(grid, map_seed(def), _prop_blocked(def, at))
	ground.setup(grid, w, h, map_seed(def), prop_plan)

	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, w, h)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	base_solid.clear()
	var covered := _spawn_buildings()
	for tile in _spawn_props():
		covered[tile] = true
	for y in h:
		for x in w:
			var tdef: Dictionary = DB.tile(str(grid[y][x]))
			if not tdef.get("walkable", true):
				base_solid[Vector2i(x, y)] = true
			if tdef.has("height") and not covered.has(Vector2i(x, y)):
				var b := Block.new()
				b.def = tdef
				b.tile_id = str(grid[y][x])
				b.tile = Vector2i(x, y)
				b.position = Iso.to_screen(Vector2(x, y))
				sort_root.add_child(b)

	for o in def.get("objects", []):
		var obj := MapObject.new()
		obj.data = o
		obj.tile = Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
		if str(o.get("type", "")) == "exit":
			# Exits stand under a stone gateway turned across the way out.
			obj.exit_dir = _exit_dir(obj.tile)
			var od: Dictionary = o.duplicate()
			od["furniture"] = str(o.get("furniture", "gate_arch"))
			od["rot"] = 1 if obj.exit_dir.x != 0.0 else 0
			obj.data = od
		obj.hp = float(o.get("hp", 0))
		obj.position = Iso.to_screen(Vector2(obj.tile))
		if obj.furniture_kind() == "flat":
			rugs.add_child(obj)
		else:
			sort_root.add_child(obj)
		objects.append(obj)
		if obj.obj_type() == "door" and _building_at_tile(obj.tile) >= 0:
			obj.hide_art = true   # the building sprite shows the real door
		if obj.obj_type() == "exit":
			obj.exit_dir = _exit_dir(obj.tile)
	refresh_objects()

	player = Actor.new()
	player.kind = "player"
	player.char_id = "player"
	player.speed = float(DB.cfg("player_speed", 4.0))
	sort_root.add_child(player)
	player.place(_nearest_walkable(at))
	last_step_tile = player.tile
	player.step_finished.connect(_on_player_step)
	player.arrived.connect(_on_player_arrived)
	Game.player_tile = player.tile
	Game.current_room = ""
	_update_room()

	_refresh_npcs(true)
	if not restored:
		_spawn_enemies()
	camera.position = player.position
	camera.reset_smoothing()
	_update_tint()
	under.queue_redraw()
	Events.map_changed.emit(id)
	call_deferred("_run_enter_triggers")


## Stable per-map seed for procedural terrain and roads ("terrain_seed" overrides).
static func map_seed(def: Dictionary) -> int:
	if def.has("terrain_seed"):
		return int(def["terrain_seed"])
	return absi(hash(str(def.get("id", "")))) % 100000


func _build_grid(def: Dictionary) -> Array:
	var out: Array = []
	var swaps: Dictionary = def.get("restore", {}) if restored else {}
	if def.has("rows"):
		var legend: Dictionary = def.get("legend", {})
		var fill := str(def.get("fill", "grass"))
		for row in def["rows"]:
			var r: Array = []
			for ch in str(row):
				r.append(str(legend.get(ch, fill)))
			out.append(r)
		RoadGen.carve(out, def.get("roads", []), map_seed(def), def.get("objects", []))
		for r in out:
			for i in (r as Array).size():
				r[i] = str(swaps.get(r[i], r[i]))
		if def.get("indoor", false):
			# Multi-room interiors drawn as a plan: a door in a wall opens it.
			for o in def.get("objects", []):
				var ox := int(o.get("x", 0))
				var oy := int(o.get("y", 0))
				if str(o.get("type", "")) == "door" and oy < out.size() and ox < (out[oy] as Array).size() and not DB.tile(str(out[oy][ox])).get("walkable", true):
					out[oy][ox] = str(def.get("door_tile", "door"))
	elif def.has("room"):
		var room: Dictionary = def["room"]
		var rw := int(room.get("w", 8))
		var rh := int(room.get("h", 6))
		for y in rh:
			var r: Array = []
			for x in rw:
				if x == 0 or y == 0:
					r.append(str(room.get("wall", "wall")))
				elif x == rw - 1 or y == rh - 1:
					r.append(str(room.get("front_wall", "wall_low")))
				else:
					r.append(str(room.get("floor", "wood_floor")))
			out.append(r)
		for patch in room.get("patches", []):
			var rect: Array = patch.get("rect", [0, 0, 0, 0])
			for y in range(int(rect[1]), int(rect[1]) + int(rect[3])):
				for x in range(int(rect[0]), int(rect[0]) + int(rect[2])):
					if y > 0 and y < rh - 1 and x > 0 and x < rw - 1:
						out[y][x] = str(patch.get("tile", "carpet"))
		for o in def.get("objects", []):
			if str(o.get("type", "")) == "door":
				out[int(o["y"])][int(o["x"])] = str(room.get("door_tile", "door"))
	return out


## The named room (from the map's "rooms") a tile is in, or {}.
## Room: {"id", "name", "rect": [x, y, w, h]}; the first match wins.
func room_at(t: Vector2i) -> Dictionary:
	for r in map_def.get("rooms", []):
		if room_rect(r).has_point(t):
			return r
	return {}


static func room_rect(r: Dictionary) -> Rect2i:
	var a: Array = r.get("rect", [0, 0, 0, 0])
	return Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))


func find_room(id: String) -> Dictionary:
	for r in map_def.get("rooms", []):
		if str(r.get("id", "")) == id:
			return r
	return {}


func inner_door_at(t: Vector2i) -> MapObject:
	for obj in objects:
		if obj.tile == t and obj.obj_type() == "inner_door":
			return obj
	return null


## The character keeping a door shut: someone inside its room doing something
## private (bathing, sleeping...), or the room's "owner" while they're in it and
## don't yet like you as much as the door's "invite_love". "" when the door is free.
func door_occupant(door: MapObject) -> String:
	var rid := str(door.data.get("room", ""))
	if rid == "":
		return ""
	var r := room_rect(find_room(rid))
	for cid in npcs:
		var a: Actor = npcs[cid]
		if not r.has_point(a.home):
			continue
		if a.activity in PRIVATE_ACTIVITIES:
			return str(cid)
		if str(cid) == str(door.data.get("owner", "")) and Game.love(str(cid)) < int(door.data.get("invite_love", 0)):
			return str(cid)
	return ""


func _activity_text(cid: String) -> String:
	var a: Actor = npcs.get(cid, null)
	if a == null:
		return "busy"
	return "asleep" if a.activity == "sleep" else a.activity


## Doors swing open while anyone stands next to them; locked doors stay shut.
func _update_doors() -> void:
	for obj in objects:
		if obj.obj_type() != "inner_door":
			continue
		var locked := door_occupant(obj) != ""
		var open := false
		if not locked:
			open = Iso.chebyshev(player.tile, obj.tile) <= 1
			for cid in npcs:
				open = open or Iso.chebyshev((npcs[cid] as Actor).tile, obj.tile) <= 1
		if open != obj.door_open or locked != obj.door_locked:
			obj.door_open = open
			obj.door_locked = locked
			obj.refresh_look()


## Which way an exit leads: off the nearest map edge.
func _exit_dir(t: Vector2i) -> Vector2:
	var d := {Vector2(-1, 0): t.x, Vector2(1, 0): w - 1 - t.x, Vector2(0, -1): t.y, Vector2(0, 1): h - 1 - t.y}
	var best := Vector2(1, 0)
	for k in d:
		if int(d[k]) < int(d[best]):
			best = k
	return best


func _update_room() -> void:
	var name := str(room_at(player.tile).get("name", "")) if player != null else ""
	if name != Game.current_room:
		Game.current_room = name
		Events.room_changed.emit(name)


func _run_enter_triggers() -> void:
	for t in map_def.get("triggers", []):
		if t.has("area"):
			continue
		_fire_trigger(t)


func _fire_trigger(t: Dictionary) -> bool:
	var once_flag := "trigger_" + str(t.get("id", ""))
	if t.has("id") and Game.has_flag(once_flag):
		return false
	if not Rules.check(t.get("if", null)):
		return false
	if t.has("id"):
		Game.set_flag(once_flag)
	Rules.apply(t.get("effects", {}))
	if t.has("scene"):
		Events.scene_requested.emit(str(t["scene"]))
	return true


# --- Objects -----------------------------------------------------------------------

func object_active(o: Dictionary) -> bool:
	if o.has("if") and not Rules.check(o["if"]):
		return false
	var id := str(o.get("id", ""))
	match str(o.get("type", "")):
		"pickup":
			if Game.has_flag("picked_" + id):
				return false
			if o.get("hidden", false) and not Game.has_flag("revealed_" + id):
				return false
		"barrier":
			if Game.has_flag("broken_" + id):
				return false
	return true


func refresh_objects() -> void:
	for obj in objects:
		obj.active = object_active(obj.data)
		obj.visible = obj.active
	_recompute_solid()


func _recompute_solid() -> void:
	for y in h:
		for x in w:
			astar.set_point_solid(Vector2i(x, y), base_solid.has(Vector2i(x, y)))
	for obj in objects:
		if obj.active and obj.is_solid():
			for t in obj.blocked_tiles():
				if _in_bounds(t):
					astar.set_point_solid(t, true)


func object_at(t: Vector2i) -> MapObject:
	for obj in objects:
		if obj.active and obj.tile == t and obj.interactive():
			return obj
	return null


# --- NPCs ----------------------------------------------------------------------------

## The routine entry that applies right now: the latest entry whose "from" hour
## has passed (wrapping to the previous day) and whose condition holds.
func routine_target(char_id: String) -> Dictionary:
	var def: Dictionary = DB.character(char_id)
	if def.has("appears_if") and not Rules.check(def["appears_if"]):
		return {}
	var entries: Array = []
	for e in def.get("routine", []):
		if Rules.check(e.get("if", null)):
			entries.append(e)
	if entries.is_empty():
		return {}
	entries.sort_custom(func(a, b): return int(a.get("from", 0)) < int(b.get("from", 0)))
	var chosen: Dictionary = entries[entries.size() - 1]
	for e in entries:
		if int(e.get("from", 0)) <= Game.hour:
			chosen = e
	if str(chosen.get("map", "")) == "":
		return {}
	return chosen


func _refresh_npcs(instant: bool) -> void:
	for cid in DB.characters:
		if cid == "player":
			continue
		var t := routine_target(str(cid))
		var here := not t.is_empty() and str(t["map"]) == map_id
		if here:
			var spot := _routine_spot(t)
			var target := _nearest_walkable(spot)
			var area := room_rect(find_room(str(t["room"]))) if t.has("room") else Rect2i()
			var a: Actor = npcs.get(cid, null)
			var fresh := a == null
			if fresh:
				a = Actor.new()
				a.char_id = str(cid)
				a.kind = "npc"
				a.speed = float(DB.cfg("npc_speed", 2.2))
				sort_root.add_child(a)
				npcs[cid] = a
			a.home = target
			a.wander_rect = area
			a.activity = str(t.get("activity", ""))
			a.wander_radius = 0 if a.activity == "sleep" else int(t.get("wander", 1))
			if fresh:
				a.place(target)
			else:
				_walk(a, target)
			a.queue_redraw()
		elif npcs.has(cid):
			if pending == npcs[cid]:
				pending = null
			npcs[cid].queue_free()
			npcs.erase(cid)


## Where a routine entry puts its character: its x/y, else the middle of its
## room ("at": an object id overrides both: the free tile next to that object).
func _routine_spot(t: Dictionary) -> Vector2i:
	if t.has("at"):
		for o in objects:
			if str(o.data.get("id", "")) == str(t["at"]):
				return o.tile
	if t.has("x"):
		return Vector2i(int(t.get("x", 0)), int(t.get("y", 0)))
	if t.has("room"):
		var r := room_rect(find_room(str(t["room"])))
		if r.has_area():
			return r.position + r.size / 2
	return Vector2i.ZERO


func _spawn_enemies() -> void:
	for e in map_def.get("enemies", []):
		var edef: Dictionary = DB.enemies.get(str(e.get("type", "")), {})
		var center := Vector2i(int(e.get("x", 0)), int(e.get("y", 0)))
		var radius := int(e.get("radius", 2))
		for i in int(e.get("count", 1)):
			var t := center
			for attempt in 12:
				var c := center + Vector2i(randi_range(-radius, radius), randi_range(-radius, radius))
				if is_walkable(c):
					t = c
					break
			var a := Actor.new()
			a.kind = "enemy"
			a.enemy_def = edef
			a.max_hp = float(edef.get("hp", 20))
			a.hp = a.max_hp
			a.speed = float(edef.get("speed", 1.5))
			a.home = t
			a.wander_radius = radius
			sort_root.add_child(a)
			a.place(_nearest_walkable(t))
			enemies.append(a)


# --- Helpers -------------------------------------------------------------------------

func _in_bounds(t: Vector2i) -> bool:
	return t.x >= 0 and t.y >= 0 and t.x < w and t.y < h


func is_walkable(t: Vector2i) -> bool:
	return _in_bounds(t) and not astar.is_point_solid(t)


func _nearest_walkable(t: Vector2i) -> Vector2i:
	if is_walkable(t):
		return t
	for r in range(1, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := t + Vector2i(dx, dy)
				if is_walkable(c):
					return c
	return t


func _walk(a: Actor, target: Vector2i) -> bool:
	if not is_walkable(target):
		return false
	var p := astar.get_id_path(a.tile, target)
	if p.is_empty():
		return false
	a.set_path(Array(p))
	return true


## Walks the player next to a solid target (or onto a walkable one).
func _walk_to_reach(target: Vector2i, stand_on: bool) -> void:
	if stand_on and is_walkable(target):
		_walk(player, target)
		return
	if Iso.chebyshev(player.tile, target) <= 1 and not player.is_moving():
		_on_player_arrived(player.tile)
		return
	var best := Vector2i(-1, -1)
	var best_len := 1 << 30
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := target + Vector2i(dx, dy)
			if (dx == 0 and dy == 0) or not is_walkable(c):
				continue
			var p := astar.get_id_path(player.tile, c)
			if not p.is_empty() and p.size() < best_len:
				best_len = p.size()
				best = c
	if best.x >= 0:
		_walk(player, best)
	else:
		pending = null


func npc_at(t: Vector2i) -> Actor:
	for cid in npcs:
		var a: Actor = npcs[cid]
		if a.tile == t or Vector2i(a.fpos.round()) == t:
			return a
	return null


func npcs_present() -> Array:
	return npcs.keys()


# --- Input -------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(player):
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var ct := Iso.to_tile(get_global_mouse_position())
		if hover_building >= 0 and buildings_live[hover_building]["door"] != null and npc_at(ct) == null:
			ct = buildings_live[hover_building]["door"]   # clicking a building walks to its entrance
		_click(ct)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact"):
		_interact_nearest()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("weather_cycle"):
		Weather.cycle()
		Events.notify.emit("Weather: " + Weather.display_name())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pulse"):
		pulse()
		get_viewport().set_input_as_handled()


func _click(t: Vector2i) -> void:
	var npc := npc_at(t)
	if npc != null:
		pending = npc
		npc.stop()
		_walk_to_reach(npc.tile, false)
		return
	var obj := object_at(t)
	if obj != null:
		pending = obj
		_walk_to_reach(obj.tile, not obj.is_solid())
		return
	pending = null
	if is_walkable(t):
		_walk(player, t)


func _interact_nearest() -> void:
	var best = null
	var best_d := 1.6
	for cid in npcs:
		var a: Actor = npcs[cid]
		var d := a.fpos.distance_to(player.fpos)
		if d < best_d:
			best_d = d
			best = a
	if best != null:
		_trigger(best)
		return
	for obj in objects:
		if obj.active and obj.interactive() and Iso.chebyshev(obj.tile, player.tile) <= 1:
			_trigger(obj)
			return


func _trigger(target) -> void:
	pending = null
	if target is Actor:
		target.stop()
		interact_npc.emit(target.char_id)
	elif target is MapObject:
		interact_object.emit(target.data)


func _on_player_arrived(t: Vector2i) -> void:
	Game.player_tile = t
	if pending == null or not is_instance_valid(pending):
		pending = null
		return
	var target_tile: Vector2i = pending.tile
	if Iso.chebyshev(t, target_tile) <= 1:
		_trigger(pending)
	elif pending is Actor:
		_walk_to_reach(target_tile, false)   # NPC moved, follow
	else:
		pending = null


func _on_player_step(t: Vector2i) -> void:
	var door := inner_door_at(t)
	if door != null:
		var who := door_occupant(door)
		if who != "":
			# Someone wants privacy: bump back out of the doorway.
			player.stop()
			pending = null
			player.place(last_step_tile)
			Game.player_tile = last_step_tile
			var a: Actor = npcs[who]
			if a.activity in PRIVATE_ACTIVITIES:
				Events.notify.emit("*knock knock*  \"Occupied!\"  %s is %s." % [DB.char_name(who), _activity_text(who)])
			else:
				Events.notify.emit("%s: \"This is my room. Knock first — and don't expect to be let in yet.\"" % DB.char_name(who))
			return
	last_step_tile = t
	Game.player_tile = t
	_update_room()
	var obj := object_at(t)
	if obj != null and obj.obj_type() in ["door", "exit"]:
		player.stop()
		pending = null
		interact_object.emit(obj.data)
		return
	var tdef: Dictionary = DB.tile(str(grid[t.y][t.x]))
	var hazard := float(tdef.get("hazard", 0))
	if hazard > 0.0:
		if ward_time > 0.0:
			_float_text("Warded", player.position, Color("#b9a6ff"))
		else:
			Game.change_stamina(-hazard)
			_float_text("-%d stamina" % int(hazard), player.position, Color("#e07a5a"))
			if Game.stamina_now <= 0.0:
				player_fainted.emit()
				return
	for tr in map_def.get("triggers", []):
		if not tr.has("area"):
			continue
		var a: Array = tr["area"]
		if Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3])).has_point(t):
			_fire_trigger(tr)


# --- Per-frame -------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	_keyboard_move()
	camera.position = player.position
	if ward_time > 0.0:
		ward_time -= delta
	if hurt_cd > 0.0:
		hurt_cd -= delta
	_update_tint()
	_update_hover()
	_update_building_hover()
	_update_building_fade(delta)
	_npc_wander(delta)
	_enemy_ai(delta)
	_update_doors()
	for p in pulses:
		p["t"] = float(p["t"]) + delta
	pulses = pulses.filter(func(p): return float(p["t"]) < 0.8)
	for f in floaters:
		f["t"] = float(f["t"]) + delta
	floaters = floaters.filter(func(f): return float(f["t"]) < 1.4)
	overlay.queue_redraw()


func _keyboard_move() -> void:
	var dir := Vector2i.ZERO
	if Input.is_action_pressed("move_up"):
		dir += Vector2i(-1, -1)
	if Input.is_action_pressed("move_down"):
		dir += Vector2i(1, 1)
	if Input.is_action_pressed("move_left"):
		dir += Vector2i(-1, 1)
	if Input.is_action_pressed("move_right"):
		dir += Vector2i(1, -1)
	dir = dir.clamp(Vector2i(-1, -1), Vector2i(1, 1))
	if dir == Vector2i.ZERO or player.is_moving():
		return
	pending = null
	var next := player.tile + dir
	if not is_walkable(next):
		# Slide along walls when moving diagonally in tile space.
		for alt in [Vector2i(dir.x, 0), Vector2i(0, dir.y)]:
			if alt != Vector2i.ZERO and is_walkable(player.tile + alt):
				next = player.tile + alt
				break
	if not is_walkable(next):
		return
	if dir.x != 0 and dir.y != 0 and next == player.tile + dir:
		if not (is_walkable(player.tile + Vector2i(dir.x, 0)) and is_walkable(player.tile + Vector2i(0, dir.y))):
			return
	player.set_path([next])


func _update_hover() -> void:
	var t := Iso.to_tile(get_global_mouse_position())
	if t == hover_tile:
		return
	hover_tile = t
	var text := ""
	for cid in npcs:
		npcs[cid].highlighted = false
		npcs[cid].queue_redraw()
	for obj in objects:
		if obj.highlighted:
			obj.highlighted = false
			obj.queue_redraw()
	var npc := npc_at(t)
	if npc != null:
		npc.highlighted = true
		npc.queue_redraw()
		var st := Game.char_state(npc.char_id)
		text = DB.char_name(npc.char_id)
		if st.get("met", false):
			text += "  ♥ %d  ⚑ %d" % [Game.love(npc.char_id), Game.obedience(npc.char_id)]
	else:
		var obj := object_at(t)
		if obj != null:
			obj.highlighted = true
			obj.queue_redraw()
			text = "" if obj.hide_art else obj.label()   # building doors use the sign
	hover_changed.emit(text)
	under.queue_redraw()


func _npc_wander(delta: float) -> void:
	wander_t -= delta
	if wander_t > 0.0:
		return
	wander_t = randf_range(1.5, 3.5)
	if npcs.is_empty():
		return
	var a: Actor = npcs[npcs.keys().pick_random()]
	if a.is_moving() or a == pending or a.wander_radius <= 0:
		return
	var r := a.wander_radius
	var t := a.home + Vector2i(randi_range(-r, r), randi_range(-r, r))
	if a.wander_rect.has_area() and not a.wander_rect.has_point(t):
		return
	if is_walkable(t) and Iso.chebyshev(t, player.tile) > 0:
		_walk(a, t)


func _enemy_ai(delta: float) -> void:
	for e: Actor in enemies:
		if e.stun > 0.0:
			continue
		var d := e.fpos.distance_to(player.fpos)
		var aggro := float(e.enemy_def.get("aggro", 5))
		e.repath_t -= delta
		if d <= aggro:
			if e.repath_t <= 0.0:
				e.repath_t = 0.6
				_walk(e, player.tile)
		elif not e.is_moving() and randf() < delta * 0.4:
			var r := e.wander_radius
			_walk(e, e.home + Vector2i(randi_range(-r, r), randi_range(-r, r)))
		if d < 0.75 and hurt_cd <= 0.0:
			hurt_cd = 1.0
			var dmg := maxf(1.0, float(e.enemy_def.get("damage", 5)) - Game.equipment_bonus("player", "defense"))
			Game.change_stamina(-dmg)
			_float_text("-%d" % int(dmg), player.position, Color("#ff6b6b"))
			if Game.stamina_now <= 0.0:
				player_fainted.emit()
				return


# --- Rhythm magic ------------------------------------------------------------------------

## Resonance Pulse: reveals hidden objects, dispels barriers, damages and stuns
## corrupted creatures, wounds corruption sources and grants a short ward that
## protects against hazardous terrain.
func pulse() -> void:
	if not Game.has_flag("learned_resonance"):
		Events.notify.emit("You feel a rhythm under the world, but don't know how to use it yet.")
		return
	var cost := 10.0
	if Game.mana_now < cost:
		Events.notify.emit("Not enough magical energy.")
		return
	Game.change_mana(-cost)
	var power := 8.0 + Game.stat("resonance") * 4.0 + Game.stat("control") * 2.0 + Game.equipment_bonus("player", "pulse_power")
	var radius := 2.5 + Game.stat("control") * 0.3
	pulses.append({"t": 0.0, "pos": player.fpos, "r": radius})
	ward_time = 6.0 + Game.stat("control") * 1.5
	Game.add_stat_xp("control", 1)

	for e: Actor in enemies.duplicate():
		if e.fpos.distance_to(player.fpos) <= radius:
			e.hp -= power
			e.stun = 1.5
			e.flash = 0.15
			e.stop()
			_float_text(str(int(power)), e.position, Color("#c9b3ff"))
			if e.hp <= 0.0:
				_kill_enemy(e)

	var changed := false
	for obj in objects:
		if not obj.active and not (obj.obj_type() == "pickup" and obj.data.get("hidden", false)):
			continue
		var d := Vector2(obj.tile).distance_to(player.fpos)
		var id := str(obj.data.get("id", ""))
		match obj.obj_type():
			"pickup":
				if obj.data.get("hidden", false) and not Game.has_flag("revealed_" + id) and d <= radius + 1.0 and Rules.check(obj.data.get("if", null)):
					Game.set_flag("revealed_" + id)
					Events.notify.emit("Something shimmers into view...")
					changed = true
			"barrier":
				if d <= radius + 0.5:
					var need := int(obj.data.get("power", 1))
					if Game.stat("resonance") >= need:
						Game.set_flag("broken_" + id)
						Events.notify.emit("The %s dissolves into notes of light." % obj.label())
						Rules.apply(obj.data.get("on_break", {}))
						changed = true
					else:
						Events.notify.emit("The veil resists. (Resonance %d needed)" % need)
			"source":
				if d <= radius + 0.5:
					if _guards_alive(obj):
						Events.notify.emit("Corrupted creatures shield the %s!" % obj.label())
					else:
						obj.hp -= power
						_float_text(str(int(power)), obj.position + Vector2(0, -40), Color("#c9b3ff"))
						if obj.hp <= 0.0:
							Rules.apply(obj.data.get("on_cleared", {}))
							changed = true
	if changed:
		refresh_objects()


func _guards_alive(obj: MapObject) -> bool:
	var r := float(obj.data.get("guard_radius", 0))
	for e: Actor in enemies:
		if Vector2(obj.tile).distance_to(e.fpos) <= r:
			return true
	return false


func _kill_enemy(e: Actor) -> void:
	enemies.erase(e)
	for item_id in e.enemy_def.get("drops", {}):
		if randf() < float(e.enemy_def["drops"][item_id]):
			Game.inventory.add(str(item_id))
			Events.notify.emit("Found %s" % DB.item(str(item_id)).get("name", item_id))
	Game.add_stat_xp("resonance", int(e.enemy_def.get("xp", 3)))
	e.queue_free()


# --- Reactions to game state ----------------------------------------------------------------

func _on_hour_passed(_day: int, _hour: int) -> void:
	if map_id == "":
		return
	_refresh_npcs(false)
	refresh_objects()
	_update_tint()


func _on_appearance_changed(char_id: String) -> void:
	if char_id == "player" and is_instance_valid(player):
		player.queue_redraw()
	elif npcs.has(char_id):
		npcs[char_id].queue_redraw()


func _on_flag_changed(_flag: String) -> void:
	if map_id == "":
		return
	var now_restored := map_def.has("restored_if") and Rules.check(map_def["restored_if"])
	if now_restored != restored:
		load_map.call_deferred(map_id, player.tile)
		return
	refresh_objects()


## Tiles that trees and lamps must leave free: building footprints, objects and
## the tiles around them, door targets, NPC routine spots, enemies, the spawn.
func _prop_blocked(def: Dictionary, at: Vector2i) -> Dictionary:
	var b := {}
	var mark := func(t: Vector2i, r: int) -> void:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				b[t + Vector2i(dx, dy)] = true
	for y in grid.size():
		for x in (grid[y] as Array).size():
			if DB.tile(str(grid[y][x])).get("footprint", false):
				mark.call(Vector2i(x, y), 1)
	for o in def.get("objects", []):
		# Exits keep a wider clearing so trees never hide them.
		mark.call(Vector2i(int(o.get("x", 0)), int(o.get("y", 0))), 2 if str(o.get("type", "")) == "exit" else 1)
	for e in def.get("enemies", []):
		mark.call(Vector2i(int(e.get("x", 0)), int(e.get("y", 0))), int(e.get("radius", 1)))
	for cid in DB.characters:
		for r in DB.characters[cid].get("routine", []):
			if str(r.get("map", "")) == map_id:
				mark.call(Vector2i(int(r.get("x", 0)), int(r.get("y", 0))), 1)
	for t in def.get("triggers", []):
		var a: Array = t.get("area", [])
		if a.size() == 4:
			for yy in range(int(a[1]), int(a[1]) + int(a[3])):
				for xx in range(int(a[0]), int(a[0]) + int(a[2])):
					b[Vector2i(xx, yy)] = true
	mark.call(at, 1)
	return b


## Trees and street lamps from the plan. Returns the tiles they replace or block.
func _spawn_props() -> Array:
	var used: Array = []
	for tr in prop_plan.get("trees", []):
		var t: Vector2i = tr["tile"]
		var node := PropSprite.make(tr["variant"], {"canopy": tr["canopy"], "fruit": tr["fruit"], "seed": tr["seed"],
			"scale": tr["scale"], "flip": tr["flip"], "grass": _grass_colors(t)})
		if node == null:
			continue
		node.position = Iso.to_screen(Vector2(t) + tr["offset"])
		sort_root.add_child(node)
		used.append(t)
	for l in prop_plan.get("lamps", []):
		var t: Vector2i = l["tile"]
		var node := PropSprite.make(l["variant"], {"canopy": Color.WHITE, "seed": float(t.x * 7 + t.y) * 0.013, "sway": 0.3, "grass": _grass_colors(t)})
		if node == null:
			continue
		node.position = Iso.to_screen(Vector2(t))
		sort_root.add_child(node)
		used.append(t)
	for t in prop_plan.get("solid", []):
		base_solid[t] = true
	return used


## Four grass colours of the terrain under a tile (for tufts at prop bases).
func _grass_colors(t: Vector2i) -> PackedColorArray:
	var out := PackedColorArray()
	var kind := str(DB.tile(str(grid[t.y][t.x])).get("terrain", ""))
	var kd: Dictionary = DB.terrain.get("kinds", {}).get(kind, {})
	if str(kd.get("type", "")) != "grass":
		return out
	var pal: Array = kd.get("palette", [])
	for i in [1, 2, 3, 4]:
		if i < pal.size():
			out.append(Color(str(pal[i])))
	return out


## Pre-rendered building sprites (data/buildings.json) replace the placeholder
## blocks of their footprint. Returns the covered tiles.
func _spawn_buildings() -> Dictionary:
	var covered := {}
	building_mats.clear()
	building_tops.clear()
	buildings_live.clear()
	hover_building = -1
	for b in DB.buildings.get(map_id, []):
		var strips := BuildingStrip.make_strips(b)
		if strips.is_empty():
			continue
		for s in strips:
			sort_root.add_child(s)
		var bmat: ShaderMaterial = (strips[0] as CanvasItem).material
		building_mats.append(bmat)
		var rect := Rect2i(int(b["x"]), int(b["y"]), int(b["w"]), int(b["h"]))
		var anchor: Array = b.get("anchor", [0, 0])
		var tex := Assets.texture(str(b["sprite"]))
		var door = null
		for o in map_def.get("objects", []):
			var ot := Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			if str(o.get("type", "")) == "door" and rect.has_point(ot):
				door = ot
		var bname := ""
		var label_ids: Array = []
		var labels: Array = map_def.get("labels", [])
		for li in labels.size():
			if rect.has_point(Vector2i(int(labels[li].get("x", 0)), int(labels[li].get("y", 0)))):
				label_ids.append(li)
				bname = str(labels[li].get("text", ""))
		buildings_live.append({"mat": bmat, "img": tex.get_image(), "rect": rect, "door": door, "name": bname,
			"label_ids": label_ids, "fade": 1.0, "size": Vector2(tex.get_size()),
			"top_left": Iso.to_screen(Vector2(rect.position)) - Vector2(float(anchor[0]), float(anchor[1]))})
		building_tops.append({"rect": rect, "top": Iso.to_screen(Vector2(rect.position)).y - float(anchor[1])})
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if y < grid.size() and x < (grid[y] as Array).size() and str(grid[y][x]) == str(b.get("tile", "")):
					covered[Vector2i(x, y)] = true
	return covered


func _building_at_tile(t: Vector2i) -> int:
	for i in buildings_live.size():
		if (buildings_live[i]["rect"] as Rect2i).has_point(t):
			return i
	return -1


## Index of the building whose visible pixels are under a screen point
## (front-most wins), or -1.
func _building_at_point(p: Vector2) -> int:
	var best := -1
	var best_y := -INF
	for i in buildings_live.size():
		var b: Dictionary = buildings_live[i]
		var local: Vector2 = p - b["top_left"]
		if not Rect2(Vector2.ZERO, b["size"]).has_point(local):
			continue
		if (b["img"] as Image).get_pixelv(Vector2i(local)).a < 0.5:
			continue
		var r: Rect2i = b["rect"]
		var front := Iso.to_screen(Vector2(r.end - Vector2i.ONE)).y
		if front > best_y:
			best_y = front
			best = i
	return best


func _update_building_hover() -> void:
	var idx := -1
	var t := hover_tile
	if npc_at(t) == null:
		var obj := object_at(t)
		if obj != null and obj.obj_type() == "door":
			idx = _building_at_tile(obj.tile)
		elif obj == null:
			idx = _building_at_point(get_global_mouse_position())
	if idx == hover_building:
		return
	if hover_building >= 0:
		(buildings_live[hover_building]["mat"] as ShaderMaterial).set_shader_parameter("hover", 0.0)
	hover_building = idx
	if idx >= 0:
		(buildings_live[idx]["mat"] as ShaderMaterial).set_shader_parameter("hover", 1.0)
		hover_changed.emit("")   # the name is shown as a sign above the door
	else:
		hover_tile = Vector2i(-9999, -9999)   # let the tile hover recompute its text
		_update_hover()


## Buildings standing between the camera and the player turn see-through.
func _update_building_fade(delta: float) -> void:
	var pp := player.position + Vector2(0, -14)
	var k := roundi(player.position.x / (Iso.TILE_W * 0.5))
	for b in buildings_live:
		var target := 1.0
		var r: Rect2i = b["rect"]
		var local: Vector2 = pp - b["top_left"]
		var k_min := r.position.x - (r.end.y - 1)
		var k_max := (r.end.x - 1) - r.position.y
		if k >= k_min and k <= k_max and Rect2(Vector2.ZERO, b["size"]).has_point(local) \
				and (b["img"] as Image).get_pixelv(Vector2i(local)).a > 0.5:
			var gy := mini(r.end.y - 1, r.end.x - 1 - k)
			var strip_y := Iso.to_screen(Vector2(gy + k, gy)).y - 1.0
			if strip_y > player.position.y:
				target = 0.42
		var f := move_toward(float(b["fade"]), target, delta * 3.0)
		if not is_equal_approx(f, float(b["fade"])):
			b["fade"] = f
			(b["mat"] as ShaderMaterial).set_shader_parameter("fade", f)


func _sign_pos(b: Dictionary) -> Vector2:
	var r: Rect2i = b["rect"]
	var d: Vector2 = Vector2(b["door"]) if b["door"] != null else Vector2(r.position.x + (r.size.x - 1) * 0.5, r.end.y - 1)
	return Iso.to_screen(Vector2(d.x, d.y + 0.5)) + Vector2(0, -88)


var _sign_styles := {}


## A name tag from the pixel UI kit (navy for buildings, cream for places).
func _draw_tag(font: Font, text: String, p: Vector2, kind: String, size: int, col: Color) -> Rect2:
	if not _sign_styles.has(kind):
		_sign_styles[kind] = UI.style(kind, 0)
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var h := float(size) + 16.0
	var box := Rect2(p.x - tw * 0.5 - 20, p.y - h * 0.5, tw + 40, h)
	overlay.draw_style_box(_sign_styles[kind], box)
	# Baseline so the glyphs' cap height sits in the middle of the tag.
	var asc := font.get_ascent(size)
	var desc := font.get_descent(size)
	var base := box.get_center().y + (asc - desc) * 0.5
	overlay.draw_string(font, Vector2(p.x - tw * 0.5, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return box


func _draw_sign(font: Font, text: String, p: Vector2) -> void:
	var box := _draw_tag(font, text, p, "tag_navy", 15, UI.LIGHT)
	overlay.draw_line(Vector2(p.x, box.end.y), Vector2(p.x, box.end.y + 8), Color("#fdd179"), 2.0)


func _update_tint() -> void:
	if map_def.get("indoor", false):
		tint.color = Color.WHITE
		RenderingServer.global_shader_parameter_set("night_amount", 0.0)
		return
	var base := Color(str(map_def.get("tint", "#ffffff"))) if not restored else Color.WHITE
	var hr := Game.hour
	var night := Color(0.55, 0.58, 0.85)
	var dusk := Color(1.0, 0.85, 0.78)
	var c := Color.WHITE
	if hr >= 21 or hr < 5:
		c = night
	elif hr >= 18:
		c = dusk.lerp(night, (hr - 18) / 3.0)
	elif hr < 7:
		c = night.lerp(Color.WHITE, (hr - 5) / 2.0)
	tint.color = c * base
	# Clouds darken the day; lightning flashes it white.
	tint.color = tint.color * Weather.darkness()
	tint.color = tint.color.lerp(Color(1.35, 1.38, 1.5), Weather.flash * 0.6)
	tint.color.a = 1.0
	var night_f := clampf((0.92 - (c * base).get_luminance()) / 0.3, 0.0, 1.0)
	var comp := Vector3(1.0 / maxf(tint.color.r, 0.2), 1.0 / maxf(tint.color.g, 0.2), 1.0 / maxf(tint.color.b, 0.2))
	for m in building_mats:
		(m as ShaderMaterial).set_shader_parameter("night", night_f)
		(m as ShaderMaterial).set_shader_parameter("tint_comp", comp)
	RenderingServer.global_shader_parameter_set("night_amount", night_f)
	RenderingServer.global_shader_parameter_set("night_tint_comp", comp)


# --- Drawing ----------------------------------------------------------------------------

func _draw_under() -> void:
	if _in_bounds(hover_tile):
		var d := Iso.diamond(Iso.to_screen(Vector2(hover_tile)))
		d.append(d[0])
		under.draw_polyline(d, Color(1, 1, 1, 0.5), 1.5)


func _draw_overlay() -> void:
	var font: Font = UI.font() if UI.font() != null else ThemeDB.fallback_font
	var skip := {}
	for b in buildings_live:
		for li in b["label_ids"]:
			skip[li] = true
	if hover_building >= 0:
		var hb: Dictionary = buildings_live[hover_building]
		if str(hb["name"]) != "":
			_draw_sign(font, str(hb["name"]), _sign_pos(hb))
	var all_labels: Array = map_def.get("labels", [])
	for li in all_labels.size():
		if skip.has(li):
			continue
		var l: Dictionary = all_labels[li]
		var lp := Iso.to_screen(Vector2(float(l.get("x", 0)), float(l.get("y", 0))))
		var lift := float(l.get("lift", 60))
		for bt in building_tops:
			if (bt["rect"] as Rect2i).has_point(Vector2i(int(l.get("x", 0)), int(l.get("y", 0)))):
				lift = maxf(lift, lp.y - float(bt["top"]) + 6.0)
		var p := lp + Vector2(0, -lift)
		var text := str(l.get("text", ""))
		_draw_tag(font, text, p, "tag_cream", 14, UI.INK)
	for obj in objects:
		if obj.obj_type() == "exit" and obj.active:
			_draw_exit_marker(font, obj)
	for p in pulses:
		var t := float(p["t"]) / 0.8
		var r := float(p["r"]) * t
		var pts := PackedVector2Array()
		for i in 33:
			var a := TAU * i / 32.0
			pts.append(Iso.to_screen(Vector2(p["pos"]) + Vector2(cos(a), sin(a)) * r))
		overlay.draw_polyline(pts, Color(0.75, 0.6, 1.0, 1.0 - t), 3.0)
	if ward_time > 0.0 and is_instance_valid(player):
		overlay.draw_arc(player.position + Vector2(0, -18), 22, 0, TAU, 24, Color(0.7, 0.6, 1.0, 0.35), 2.0)
	for f in floaters:
		var ft := float(f["t"])
		overlay.draw_string(font, Vector2(f["pos"]) + Vector2(-40, -40 - ft * 30), str(f["text"]), HORIZONTAL_ALIGNMENT_CENTER, 80, 13, Color(f["color"], 1.0 - ft / 1.4))


## Always-on-top marker for a map exit: a destination tag with an arrow that
## points the way out, bobbing gently, so trees and buildings can't hide it.
func _draw_exit_marker(font: Font, obj: MapObject) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var base := Iso.to_screen(Vector2(obj.tile)) + Vector2(0, -104 + sin(t * 2.4) * 3.0)
	var box := _draw_tag(font, obj.label(), base, "tag_navy", 14, UI.LIGHT)
	var sd := Iso.to_screen(obj.exit_dir).normalized()
	var side := 1.0 if sd.x >= 0.0 else -1.0
	var c := Vector2(box.end.x + 14.0 if side > 0 else box.position.x - 14.0, box.get_center().y)
	c += sd * (2.0 + sin(t * 4.0) * 2.0)
	var nrm := Vector2(-sd.y, sd.x)
	# Arrow: a shaft and a head, outlined in ink like the UI kit.
	var tail := c - sd * 9.0
	var neck := c + sd * 3.0
	var tip := c + sd * 13.0
	var head := PackedVector2Array([tip, neck + nrm * 8.0, neck - nrm * 8.0])
	overlay.draw_line(tail, neck, UI.INK, 7.0)
	var ring := head.duplicate()
	ring.append(head[0])
	overlay.draw_colored_polygon(head, Color("#fdd179"))
	overlay.draw_polyline(ring, UI.INK, 2.0)
	overlay.draw_line(tail, neck + sd * 1.0, Color("#fdd179"), 3.5)
	overlay.draw_line(Vector2(base.x, box.end.y), Vector2(base.x, box.end.y + 10), Color("#fdd179"), 2.0)


func _float_text(text: String, pos: Vector2, col: Color) -> void:
	floaters.append({"t": 0.0, "pos": pos, "text": text, "color": col})
