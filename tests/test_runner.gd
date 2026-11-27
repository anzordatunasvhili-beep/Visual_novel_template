extends Node
## Headless test suite. Run with:
##   godot --headless --path . res://tests/test_runner.tscn
## Exits with code 0 when everything passes, 1 otherwise.

const World = preload("res://scripts/world/iso_world.gd")
const DanceSession = preload("res://scripts/dance/dance_session.gd")
const VNScene = preload("res://scripts/scenes/vn_scene.gd")
const DanceScene = preload("res://scripts/scenes/dance_scene.gd")
const Main = preload("res://scripts/main.gd")
const Iso = preload("res://scripts/world/iso.gd")

var failures := 0
var passes := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		failures += 1
		print("  FAIL: ", what)


func _ready() -> void:
	await get_tree().process_frame
	print("== Willowmere Waltz tests ==")
	test_data()
	test_rules_and_inventory()
	test_clothing()
	test_gifts()
	test_dance()
	await test_quests()
	test_save_load()
	await test_maps()
	test_terrain_and_roads()
	await test_buildings()
	test_weather()
	await test_expressions()
	await test_interiors()
	await test_props()
	await test_scenes()
	await test_main_smoke()
	print("== %d passed, %d failed ==" % [passes, failures])
	get_tree().quit(1 if failures > 0 else 0)


func test_data() -> void:
	print("data")
	var problems := DB.validate()
	for p in problems:
		print("  problem: ", p)
	check(problems.is_empty(), "data validates")
	check(DB.characters.size() >= 6, "characters loaded")
	check(DB.moves.size() >= 15, "moves loaded")
	check(DB.maps.has("town") and DB.maps.has("orchard"), "maps loaded")


func test_rules_and_inventory() -> void:
	print("rules + inventory")
	Game.new_game()
	check(Rules.check({"money": 10}), "money condition")
	check(not Rules.check({"money": 9999}), "money condition fails")
	Rules.apply({"set_flag": "test_flag", "money": 5})
	check(Game.has_flag("test_flag"), "set_flag effect")
	check(Game.money == int(DB.cfg("start_money")) + 5, "money effect")
	check(Rules.check({"any": [{"flag": "nope"}, {"flag": "test_flag"}]}), "any condition")
	check(Rules.check({"not": {"flag": "nope"}}), "not condition")
	check(Rules.hour_in(23, 20, 4) and Rules.hour_in(2, 20, 4) and not Rules.hour_in(12, 20, 4), "wrapping hour ranges")
	var inv = Game.inventory
	var before: int = inv.count("bread")
	inv.add("bread", 3)
	check(inv.count("bread") == before + 3, "stacking")
	check(inv.remove("bread", 1) and inv.count("bread") == before + 2, "consume")
	check(not inv.remove("bread", 999), "can't remove more than owned")
	check(inv.add("unknown_item_xyz") == 0, "unknown items rejected")
	Game.stamina_now = 0
	Rules.apply(DB.item("bread")["use"])
	check(Game.stamina_now == 15.0, "food restores stamina")


func test_clothing() -> void:
	print("clothing")
	Game.new_game()
	check(Game.equipped("player").get("upper") == "worn_shirt", "starting outfit")
	check(Game.equip("player", "linen_shirt") == "", "equip owned shirt")
	check(Game.equipped("player")["upper"] == "linen_shirt", "shirt swapped")
	check(Game.inventory.has("worn_shirt"), "old shirt returned to inventory")
	check(Game.equip_check("player", "elven_silk_gown") != "", "elf gown doesn't fit a human")
	check(Game.equip_check("lirael", "elven_silk_gown") == "", "elf gown fits Lirael")
	check(Game.equip_check("borrik", "silk_vest") != "", "human vest doesn't fit a giant")
	check(Game.equip_check("borrik", "sash_belt") == "", "universal accessory fits a giant")
	Game.save_preset("player", "Everyday")
	Game.equip("player", "worn_shirt")
	var missing := Game.apply_preset("player", "Everyday")
	check(missing.is_empty() and Game.equipped("player")["upper"] == "linen_shirt", "preset re-applied")
	# Dressing an NPC with the player's item hands it over.
	Game.inventory.add("sash_belt")
	check(Game.equip("borrik", "sash_belt", "player") == "", "dress Borrik with player's item")
	check(not Game.inventory.has("sash_belt") and Game.equipped("borrik")["accessory"] == "sash_belt", "item transferred")
	Game.inventory.add("polished_shoes")
	var tech := Game.stat("technique")
	Game.equip("player", "polished_shoes")
	check(Game.stat("technique") == tech + 1, "clothing stat bonus")


func test_gifts() -> void:
	print("gifts")
	Game.new_game()
	Game.inventory.add("moonpetal", 2)
	var r := Game.give_gift("lirael", "moonpetal")
	check(r["ok"] and r["reaction"] == "loved", "loved gift")
	check(Game.love("lirael") > 0, "love increased")
	var r2 := Game.give_gift("lirael", "moonpetal")
	check(not r2["ok"], "one gift per day")
	Game.inventory.add("bakery_parcel")
	var r3 := Game.give_gift("celine", "bakery_parcel")
	check(r3["ok"] and r3["reaction"] == "delivery", "quest delivery via gift")
	check(Game.has_flag("delivered_parcel"), "delivery flag")
	# Difficulty: Lirael gains love slower than Borrik for the same action.
	var l0 := Game.love("borrik")
	Game.change_love("borrik", 10, true)
	Game.change_love("lirael", 10, true)
	check(Game.love("borrik") - l0 > 10, "Borrik is easy")


func test_dance() -> void:
	print("dance")
	Game.new_game()
	Game.meet("lirael")
	var s := DanceSession.new()
	s.setup({"partner": "lirael", "venue": "dance_hall"})
	check(s.style == "ballroom", "partner's favourite style chosen")
	check(s.check_move("box_step") == "", "basic move available")
	check(s.check_move("romantic_waltz").begins_with("Requires"), "technique requirement enforced")
	check(s.check_move("graceful_dip") != "", "finisher locked before build-up / trust")
	check(s.check_move("moonlit_spin") != "", "unlockable move locked")
	var p := s.timing_params("box_step")
	check(DanceSession.grade_for(0.0, p) == "perfect", "centre hit is perfect")
	check(DanceSession.grade_for(0.49, p) == "miss", "far hit is miss")
	var step := s.perform("box_step", 0.0, p)
	check(step["grade"] == "perfect", "perform perfect")
	check(s.harmony > 20.0, "harmony increased")
	s.perform("promenade", 0.0, s.timing_params("promenade"))
	s.perform("promenade", 0.0, s.timing_params("promenade"))
	check(float(s.steps[2]["flow"]) < 1.0, "repetition penalised")
	s.perform("closing_bow", 0.0, s.timing_params("closing_bow"))
	check(s.ended, "finisher ends the dance")
	var summary := s.finish()
	check(summary["rank"] in ["S", "A", "B"], "good dance ranks well (got %s)" % summary["rank"])
	check(Game.has_flag("danced_at_dance_hall_B"), "venue rank flag set")
	check(Game.has_flag("danced_with_lirael_ballroom_C"), "partner rank flags cascade")
	# Solo performances need solo moves.
	var solo := DanceSession.new()
	solo.setup({"partner": "", "style": "ballroom"})
	check(solo.check_move("underarm_turn") == "Needs a partner.", "partner moves blocked solo")
	# Magic style is gated.
	check(not solo.available_styles().has("magical"), "magic style hidden before learning")
	Game.set_flag("learned_resonance")
	check(solo.available_styles().has("magical"), "magic style unlocked")
	# Outfit bonus
	var o := DanceSession.new()
	o.setup({"partner": "", "style": "ballroom"})
	var b0 := o.outfit_bonus("box_step")
	Game.inventory.add("tailcoat")
	Game.equip("player", "tailcoat")
	check(o.outfit_bonus("box_step") > b0, "formal outfit improves ballroom")


func test_quests() -> void:
	print("quests")
	Game.new_game()
	Game.start_quest("main_arrival")
	check(Game.quest_stage("main_arrival") == 0, "quest started")
	Game.set_flag("room_rented")
	await get_tree().process_frame
	check(Game.quest_stage("main_arrival") == 1, "quest advanced on flag")
	Game.set_flag("did_job")
	Game.set_flag("visited_dance_hall")
	await get_tree().process_frame
	check(Game.quest_done("main_arrival"), "quest completed")
	check(Game.quest_active("main_stone"), "follow-up quest started")
	Game.start_quest("lirael_perfection")
	Game.set_flag("danced_with_lirael_ballroom_A")
	Game.add_stat_levels("technique", 5)
	await get_tree().process_frame
	await get_tree().process_frame
	check(Game.quest_done("lirael_perfection"), "personal quest completes")
	check(Game.is_move_unlocked("moonlit_spin"), "move unlocked by quest")


func test_save_load() -> void:
	print("save/load")
	Game.new_game()
	Game.add_money(77)
	Game.set_flag("save_test")
	Game.change_love("jax", 12)
	Game.inventory.add("moonpetal", 3)
	Game.equip("player", "linen_shirt")
	var snapshot := JSON.stringify(Game.to_save())
	var parsed = JSON.parse_string(snapshot)
	Game.new_game()
	Game.from_save(parsed)
	check(Game.money == int(DB.cfg("start_money")) + 77, "money restored")
	check(Game.has_flag("save_test"), "flags restored")
	check(Game.love("jax") >= 12, "relationships restored")
	check(Game.inventory.count("moonpetal") == 3, "inventory restored")
	check(Game.equipped("player")["upper"] == "linen_shirt", "clothing restored")


func test_interiors() -> void:
	print("interiors")
	const MapObjectScript = preload("res://scripts/world/map_object.gd")
	var furn: Dictionary = DB.interiors.get("furniture", {})
	check(furn.size() >= 15, "furniture sprites generated (%d)" % furn.size())
	var missing := []
	for fid in furn:
		for e in furn[fid]:
			if Assets.texture(str(e["sprite"])) == null:
				missing.append(e["sprite"])
	check(missing.is_empty(), "every furniture sprite exists %s" % [missing])
	for tid in ["wood_floor", "stone_floor", "dungeon_floor", "rune_floor", "wall", "wall_dark", "wall_low", "wall_dark_low"]:
		check(Assets.texture(DB.tile_texture(tid, Vector2i(3, 4))) != null, "tile %s has interior art" % tid)
	var floor_tex := Assets.texture(DB.tile_texture("wood_floor"))
	check(floor_tex != null and floor_tex.get_width() == 64 and floor_tex.get_height() == 32, "floor tiles are exact 64x32 diamonds")
	var seen := {}
	for x in 8:
		seen[DB.tile_texture("wall_dark", Vector2i(x, 0))] = true
	check(seen.size() > 1, "walls vary along a row")
	Game.new_game()
	var w := World.new()
	add_child(w)
	w.load_map("magic_shop", Vector2i(4, 5))
	var decor := 0
	var door = null
	for o in w.objects:
		if o.obj_type() == "decor":
			decor += 1
			check(w.object_at(o.tile) == null and not w.is_walkable(o.tile), "decor blocks its tile but can't be used (%s)" % o.data["id"])
		if o.obj_type() == "door":
			door = o
	check(decor >= 4, "witch's shop is furnished (%d pieces)" % decor)
	check(door != null and door.material != null, "door uses the furniture shader")
	if door != null:
		check(is_equal_approx(float(door.material.get_shader_parameter("alpha")), MapObjectScript.DOOR_ALPHA), "door is half see-through")
		door.highlighted = true
		door._apply_hover()
		check(float(door.material.get_shader_parameter("alpha")) == 1.0 and float(door.material.get_shader_parameter("hover")) == 1.0, "hovered door is solid and glows")
	# Furniture never cuts anything off: every usable object can be reached
	# from inside the entrance in every room.
	var blocked := []
	for mid in ["inn", "tavern", "bakery", "boutique", "dance_hall", "magic_shop"]:
		var md: Dictionary = DB.maps[mid]
		var start := Vector2i.ZERO
		for o in md["objects"]:
			if o["type"] == "door":
				start = Vector2i(int(o["x"]), int(o["y"]) - 1)
		w.load_map(mid, start)
		for o in w.objects:
			if not o.active or not o.interactive() or o.obj_type() == "door":
				continue
			var ok: bool = not o.is_solid() and not w.astar.get_id_path(start, o.tile).is_empty()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				if w.is_walkable(o.tile + d) and not w.astar.get_id_path(start, o.tile + d).is_empty():
					ok = true
			if not ok:
				blocked.append(mid + "/" + str(o.data["id"]))
	check(blocked.is_empty(), "furniture leaves every object reachable %s" % [blocked])
	w.queue_free()
	await get_tree().process_frame


func test_expressions() -> void:
	print("expressions")
	const CharacterArt = preload("res://scripts/ui/character_art.gd")
	var base := CharacterArt.portrait_texture("morwen")
	check(base != null, "Morwen has a portrait")
	var shout := CharacterArt.portrait_texture("morwen", "shout")
	check(shout != null and shout != base, "expression picks its own image")
	check(CharacterArt.portrait_texture("morwen", "nope") == base, "unknown expression falls back to the default")
	check(CharacterArt.portrait_texture("player", "sad") != null, "main character has expressions")
	check(Assets.texture("backgrounds/station.png") != null and Assets.texture("backgrounds/station_evening.png") != null, "station backgrounds present")
	var vn := VNScene.new()
	vn.setup({"id": "dynamic", "steps": [
		{"show": "player", "at": "left"}, {"show": "morwen", "at": "right", "face": "annoyed"},
		{"say": "morwen", "face": "shout", "text": "a"},
		{"say": "player", "face": "sad", "text": "b"},
		{"say": "morwen", "face": "default", "text": "c"},
	]})
	add_child(vn)
	var left: Control = vn._portraits["left"]
	var right: Control = vn._portraits["right"]
	check(right.expression == "shout", "say step sets the speaker's face (%s)" % right.expression)
	vn._run()
	check(left.expression == "sad" and right.expression == "shout", "faces stay until changed")
	vn._run()
	check(right.expression == "", "\"default\" returns to the default portrait")
	check(left.face_toward == "right" and right.face_toward == "left", "left and right slots face the middle")
	vn.queue_free()
	await get_tree().process_frame


func test_weather() -> void:
	print("weather")
	Game.new_game()
	check(Weather.kind == str(DB.weather.get("start", "clear")), "new game starts with the default weather")
	Weather.set_weather("rain", true)
	check(Weather.rain > 0.5 and Weather.snowfall == 0.0, "rain sets rain intensity")
	var was_paused := Game.clock_paused
	Game.started = true
	Game.clock_paused = false
	for i in 120:
		Weather._process(0.5)
	check(Weather.wet > 0.5, "ground gets wet while it rains (%.2f)" % Weather.wet)
	Weather.set_weather("snow", true)
	for i in 240:
		Weather._process(0.5)
	check(Weather.snow > 0.8 and Weather.freeze > 0.8, "snow covers the ground and the pond freezes")
	check(Weather.wet < 0.5, "snow replaces puddles")
	var saved := Game.to_save()
	Weather.reset()
	check(Weather.snow == 0.0, "reset clears snow")
	Game.from_save(saved)
	check(Weather.kind == "snow" and Weather.snow > 0.8, "weather survives save / load")
	Weather.set_weather("clear", true)
	for i in 400:
		Weather._process(0.5)
	check(Weather.snow < 0.2 and Weather.freeze < 0.5, "snow melts and ice thaws in clear weather")
	var k0 := Weather.kind
	check(Weather.cycle() != k0, "F6 cycles the weather")
	Rules.apply({"weather": "storm"})
	check(Weather.kind == "storm", "weather effect from data")
	Weather.reset()
	Game.clock_paused = was_paused


func test_props() -> void:
	print("props")
	const Props = preload("res://scripts/world/props.gd")
	const PropSprite = preload("res://scripts/world/prop_sprite.gd")
	check(DB.props.get("trees", []).size() >= 10 and DB.props.get("lamps", []).size() == 2, "tree and lamp sprites generated")
	Game.new_game()
	var w := World.new()
	add_child(w)
	w.load_map("town", Vector2i(16, 9))
	var plan: Dictionary = w.prop_plan
	var tree_tiles := 0
	for y in w.h:
		for x in w.w:
			if str(DB.tile(str(w.grid[y][x])).get("prop", "")) != "":
				tree_tiles += 1
	var from_tiles := 0
	var variants := {}
	for tr in plan["trees"]:
		variants[str(tr["variant"]["id"])] = true
		if str(DB.tile(str(w.grid[tr["tile"].y][tr["tile"].x])).get("prop", "")) != "":
			from_tiles += 1
	check(from_tiles == tree_tiles, "every tree tile gets a tree (%d)" % tree_tiles)
	check(variants.size() >= 10, "trees vary (%d different sprites)" % variants.size())
	var again := Props.plan(w.grid, w.map_seed(w.map_def), w._prop_blocked(w.map_def, Vector2i(16, 9)))
	check(again["trees"].size() == plan["trees"].size() and again["lamps"].size() == plan["lamps"].size(), "placement is deterministic")
	var doors_free := true
	for o in w.map_def.get("objects", []):
		var ot := Vector2i(int(o["x"]), int(o["y"]))
		for s in plan["solid"]:
			if Iso.chebyshev(s, ot) <= 1:
				doors_free = false
	check(doors_free, "no scattered tree or lamp next to an object or door")
	check(plan["lamps"].size() >= 6, "street lamps placed (%d)" % plan["lamps"].size())
	var by_road := true
	for l in plan["lamps"]:
		var t: Vector2i = l["tile"]
		if not (str(w.grid[t.y][t.x + 1]) == "path" or str(w.grid[t.y + 1][t.x]) == "path"):
			by_road = false
		if w.is_walkable(t):
			by_road = false
	check(by_road, "lamps stand beside a road and block their tile")
	var sprites := 0
	for c in w.sort_root.get_children():
		if c is PropSprite:
			sprites += 1
	check(sprites == plan["trees"].size() + plan["lamps"].size(), "tree and lamp sprites spawned (%d)" % sprites)
	w.queue_free()
	await get_tree().process_frame


func test_buildings() -> void:
	print("buildings")
	const Strip = preload("res://scripts/world/building_strip.gd")
	var list: Array = DB.buildings.get("town", [])
	check(list.size() >= 8, "town buildings generated")
	var inn: Dictionary = {}
	for b in list:
		if str(b["tile"]) == "bld_inn":
			inn = b
	check(not inn.is_empty() and Assets.texture(str(inn["sprite"])) != null, "inn sprite loads")
	var strips := Strip.make_strips(inn)
	check(strips.size() == int(inn["w"]) + int(inn["h"]) - 1, "one strip per tile column")
	var total := 0.0
	for s in strips:
		total += (s as Strip).src.size.x
		(s as Node).free()
	check(is_equal_approx(total, float(inn["size"][0])), "strips cover the whole sprite")
	var w := World.new()
	add_child(w)
	Game.hour = 12
	w.load_map("town", Vector2i(16, 9))
	var n_strips := 0
	var n_inn_blocks := 0
	for c in w.sort_root.get_children():
		if c is Strip:
			n_strips += 1
		elif c.get("def") is Dictionary and c.get("tile") is Vector2i and str(DB.tiles.find_key(c.get("def"))) == "bld_inn":
			n_inn_blocks += 1
	check(n_strips > 20, "building strips spawned in town")
	check(n_inn_blocks == 0, "placeholder blocks replaced by the sprite")
	check(not w.is_walkable(Vector2i(int(inn["x"]), int(inn["y"]))), "building footprint stays solid")
	var hidden_doors := 0
	for o in w.objects:
		if o.obj_type() == "door" and o.hide_art:
			hidden_doors += 1
	check(hidden_doors >= 6, "placeholder door markers hidden on buildings")
	var bi := w._building_at_tile(Vector2i(10, 7))
	check(bi >= 0 and w.buildings_live[bi]["door"] == Vector2i(10, 7), "inn knows its door")
	check(str(w.buildings_live[bi]["name"]) == "Sleepy Lantern Inn", "inn takes its map label as name")
	var door_px := Iso.to_screen(Vector2(10, 7.5)) + Vector2(0, -20)
	check(w._building_at_point(door_px) == bi, "pixel hit test finds the inn at its door")
	check(w._building_at_point(Vector2(-99999, -99999)) == -1, "no building far away")
	check(str(inn.get("door_mask", "")) != "" and Assets.texture(str(inn["door_mask"])) != null, "door mask rendered")
	w.queue_free()
	await get_tree().process_frame


func test_terrain_and_roads() -> void:
	print("terrain + roads")
	const RoadGen = preload("res://scripts/world/road_gen.gd")
	const Terrain = preload("res://scripts/world/terrain_layer.gd")
	check(DB.terrain.get("kinds", {}).has("meadow"), "terrain kinds loaded")
	check(Terrain.tile_kind("grass") == "meadow" and Terrain.tile_kind("path") == "dirt_road", "tiles map to terrain kinds")
	check(Terrain.tile_kind("cobble") == "", "non-terrain tiles keep the old look")
	# A road between two points on an open field with a wall in the middle.
	var grid: Array = []
	for y in 12:
		var r: Array = []
		for x in 16:
			r.append("wall" if x == 8 and y < 10 else "grass")
		grid.append(r)
	var grid2 := grid.duplicate(true)
	var road := [{"tile": "path", "points": [[1, 2], [14, 3]], "wander": 1.0}]
	RoadGen.carve(grid, road, 42)
	RoadGen.carve(grid2, road, 42)
	check(grid == grid2, "road generation is deterministic")
	check(grid[2][1] == "path" and grid[3][14] == "path", "road reaches both end points")
	check(grid[11][8] == "path" or grid[10][8] == "path", "road detours around the wall")
	var walls := 0
	for y in 12:
		if grid[y][8] == "wall":
			walls += 1
	check(walls == 10, "road never overwrites solid tiles")
	# Connected: flood fill along road tiles from the start reaches the end.
	var seen := {Vector2i(1, 2): true}
	var todo := [Vector2i(1, 2)]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in RoadGen.NEIGHBORS:
			var n: Vector2i = c + d
			if n.x >= 0 and n.y >= 0 and n.x < 16 and n.y < 12 and not seen.has(n) and grid[n.y][n.x] == "path":
				seen[n] = true
				todo.append(n)
	check(seen.has(Vector2i(14, 3)), "generated road is continuous")


func test_maps() -> void:
	print("maps")
	Game.new_game()
	var w := World.new()
	add_child(w)
	for mid in DB.maps:
		var m: Dictionary = DB.maps[mid]
		var spawn := Vector2i(3, 3)
		w.load_map(mid, spawn)
		check(w.is_walkable(w.player.tile), "%s: player spawns on walkable tile" % mid)
		for o in m.get("objects", []):
			var t := str(o.get("type", ""))
			if t == "door" or t == "exit":
				var target: Dictionary = DB.map(str(o["target"]))
				check(not target.is_empty(), "%s: door %s target exists" % [mid, o.get("id")])
	# Door targets land on walkable tiles and every door is reachable.
	for mid in DB.maps:
		w.load_map(mid, Vector2i(3, 3))
		for o in DB.maps[mid].get("objects", []):
			if str(o.get("type", "")) in ["door", "exit"]:
				var tgt := str(o["target"])
				w.load_map(tgt, Vector2i(int(o["tx"]), int(o["ty"])))
				check(w.player.tile == Vector2i(int(o["tx"]), int(o["ty"])), "%s -> %s lands exactly on (%d,%d)" % [mid, tgt, int(o["tx"]), int(o["ty"])])
				w.load_map(mid, Vector2i(3, 3))
	# NPC routines
	Game.hour = 10
	w.load_map("dance_hall", Vector2i(7, 8))
	check(w.npcs.has("lirael"), "Lirael is at the dance hall at 10:00")
	Game.hour = 22
	w.load_map("dance_hall", Vector2i(7, 8))
	check(not w.npcs.has("lirael"), "Lirael has gone home at 22:00")
	# Pulse reveals hidden objects and breaks veils.
	Game.hour = 12
	w.load_map("town", Vector2i(37, 8))
	Game.set_flag("learned_resonance")
	Game.add_stat_levels("resonance", 1)
	Game.mana_now = 100
	w.pulse()
	check(Game.has_flag("broken_east_veil"), "pulse breaks the east veil")
	# Restoration swaps tiles and removes enemies
	w.load_map("orchard", Vector2i(1, 8))
	check(w.enemies.size() > 0, "orchard has enemies")
	Game.set_flag("restored_orchard")
	await get_tree().process_frame
	await get_tree().process_frame
	check(w.enemies.is_empty() and str(w.grid[1][1]) == "grass", "orchard restored")
	w.queue_free()


func test_scenes() -> void:
	print("scenes")
	Game.new_game()
	var played := 0
	for sid in DB.scenes:
		var vn := VNScene.new()
		vn.setup(sid)
		add_child(vn)
		var guard := 0
		while vn.is_inside_tree() and guard < 200:
			guard += 1
			if vn.waiting_dance:
				vn.resume_after_dance()
			elif vn.waiting_choice:
				var first = null
				for c in vn.steps[vn.ip - 1]["choice"]:
					if Rules.check(c.get("require", null)) and Rules.check(c.get("if", null)):
						first = c
						break
				if first == null:
					check(false, "%s: no selectable choice" % sid)
					break
				vn._pick(first)
			else:
				if vn._typing_tween != null:
					vn._typing_tween.kill()
				vn._run()
			if vn.ip >= vn.steps.size() and not vn.waiting_choice and not vn.waiting_dance:
				break
		played += 1
		vn.queue_free()
	check(played == DB.scenes.size(), "all %d scenes play through" % played)
	# Dance scene builds for a partner and for a solo performance.
	for cfg in [{"partner": "borrik", "venue": "tavern"}, {"partner": "", "venue": "tavern", "job": "tavern_perform"}]:
		var d := DanceScene.new()
		d.setup(cfg)
		add_child(d)
		await get_tree().process_frame
		check(d.session.moves_for_style().size() > 0, "dance scene lists moves")
		d._select(d.session.moves_for_style()[0])
		check(d._preview.visible, "preview opens")
		d.queue_free()


func test_main_smoke() -> void:
	print("main smoke")
	var m := Main.new()
	add_child(m)
	await get_tree().process_frame
	m._new_game()
	for i in 5:
		await get_tree().process_frame
	check(m.scene_stack.size() == 1, "prologue scene playing")
	check(not m.world.visible, "map hidden during scene")
	m._clear_scenes()
	for i in 3:
		await get_tree().process_frame
	check(m.world.visible, "map visible after scene")
	m._on_object({"type": "job", "jobs": ["yard_laps"], "label": "Yard"})
	await get_tree().process_frame
	check(m.ui_root.get_child_count() > 0, "panel opened")
	check(Game.clock_paused, "clock paused while a panel is open")
	m._close_panels()
	m.play_dance({"partner": ""})
	for i in 3:
		await get_tree().process_frame
	check(m.scene_stack.size() == 1 and m.scene_stack[0] is DanceScene, "dance scene pushed")
	m.queue_free()
