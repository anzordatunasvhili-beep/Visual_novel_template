extends Node2D
## Procedural pixel-art ground (grass, flowers, dirt roads) drawn by
## res://shaders/terrain.gdshader over the whole map in one quad. Tiles opt in
## with "terrain": "<kind>" in tiles.json; kinds, palettes and wind settings
## live in data/terrain.json. A tile with a real texture asset keeps it.

const Iso = preload("res://scripts/world/iso.gd")
const SHADER := preload("res://shaders/terrain.gdshader")
const SLOTS := 16
const MARGIN := 24.0

var bounds := Rect2()
var kind_slots: Dictionary = {}   # kind id -> slot 1..8


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Kind id used for a tile, or "" when the tile is drawn the old way.
static func tile_kind(tid: String) -> String:
	var def: Dictionary = DB.tile(tid)
	var kind := str(def.get("terrain", ""))
	if kind == "" or not DB.terrain.get("kinds", {}).has(kind):
		return ""
	var tex := str(def.get("texture", ""))
	if tex != "" and Assets.exists(tex):
		return ""
	return kind


## plan: from props.gd (trees for shadows, lamps for light pools), may be empty.
func setup(grid: Array, w: int, h: int, seed_value: int, plan: Dictionary = {}) -> void:
	var data: Dictionary = DB.terrain
	var kinds: Dictionary = data.get("kinds", {})
	kind_slots.clear()
	var palette := PackedColorArray()
	palette.resize(SLOTS * 6)
	var ka := PackedVector4Array()
	ka.resize(SLOTS)
	var kb := PackedVector4Array()
	kb.resize(SLOTS)
	var max_blades := 0.0
	var max_flowers := 0.0
	var slot := 1
	for kid in kinds:
		if slot >= SLOTS:
			push_warning("Terrain: more than %d kinds, %s ignored" % [SLOTS - 1, kid])
			break
		var k: Dictionary = kinds[kid]
		kind_slots[kid] = slot
		var cols: Array = k.get("palette", [])
		for i in 6:
			palette[slot * 6 + i] = Color(str(cols[mini(i, cols.size() - 1)])) if not cols.is_empty() else Color.MAGENTA
		var type_id: float = {"grass": 1.0, "dirt": 2.0, "water": 3.0}.get(str(k.get("type", "grass")), 1.0)
		var blades := float(k.get("blades", 0.0))
		var flowers := float(k.get("flowers", 0.0))
		ka[slot] = Vector4(type_id, blades, float(k.get("blade_height", 5)), flowers)
		kb[slot] = Vector4(float(k.get("wind", 1.0)), float(k.get("pebbles", 0.0)), 0.0, 0.0)
		if type_id == 1.0:
			max_blades = maxf(max_blades, blades * 1.65)
			max_flowers = maxf(max_flowers, flowers)
		slot += 1
	# Water kinds name the dirt kind used for their bank.
	for kid in kind_slots:
		var bank := str(kinds[kid].get("bank", ""))
		if kind_slots.has(bank):
			var v: Vector4 = kb[kind_slots[kid]]
			kb[kind_slots[kid]] = Vector4(v.x, v.y, float(kind_slots[bank]), v.w)

	# Per tile: R = kind slot, G = flags (1 building footprint, 2 within 2 tiles of
	# one, 4 water, 8 next to water) so the shader only does that work where needed.
	var slots := []
	var flags := []
	var fp_cells: Array = []
	var water_cells: Array = []
	for y in h:
		var srow := []
		var frow := []
		for x in w:
			var tid := str(grid[y][x])
			var kind := tile_kind(tid)
			var s: int = kind_slots.get(kind, 0)
			srow.append(s)
			var f := 0
			if DB.tile(tid).get("footprint", false):
				f |= 1
				fp_cells.append(Vector2i(x, y))
			if s > 0 and str(kinds[kind].get("type", "")) == "water":
				f |= 4
				water_cells.append(Vector2i(x, y))
			frow.append(f)
		slots.append(srow)
		flags.append(frow)
	for c: Vector2i in fp_cells:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				_flag(flags, c.x + dx, c.y + dy, w, h, 2)
	# Trees: flag 16 on the tile (+32 around it) and the trunk offset in B.
	var jit := {}
	for tr in plan.get("trees", []):
		var tt: Vector2i = tr["tile"]
		_flag(flags, tt.x, tt.y, w, h, 16)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				_flag(flags, tt.x + dx, tt.y + dy, w, h, 32)
		var o: Vector2 = tr["offset"]
		jit[tt] = int(clampf(round((o.x / 0.6 + 0.5) * 15.0), 0, 15)) + 16 * int(clampf(round((o.y / 0.6 + 0.5) * 15.0), 0, 15))
	for c: Vector2i in water_cells:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				_flag(flags, c.x + dx, c.y + dy, w, h, 8)
	var img := Image.create(maxi(w, 1), maxi(h, 1), false, Image.FORMAT_RGBA8)
	var any := false
	for y in h:
		for x in w:
			if int(slots[y][x]) > 0:
				any = true
			img.set_pixel(x, y, Color8(int(slots[y][x]), int(flags[y][x]), int(jit.get(Vector2i(x, y), 119)), 255))
	visible = any

	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("tile_data", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("map_size", Vector2i(w, h))
	mat.set_shader_parameter("pixel_size", float(data.get("pixel_size", 2)))
	mat.set_shader_parameter("tile_size", Vector2(Iso.TILE_W, Iso.TILE_H))
	var ld: Array = data.get("light_dir", [-1.0, -0.6])
	mat.set_shader_parameter("light_dir", Vector2(float(ld[0]), float(ld[1])))
	mat.set_shader_parameter("edge_warp", float(data.get("edge_warp", 0.3)))
	mat.set_shader_parameter("clump_scale", float(data.get("clump_scale", 0.55)))
	mat.set_shader_parameter("dither", float(data.get("dither", 0.55)))
	var wind: Dictionary = data.get("wind", {})
	mat.set_shader_parameter("wind_speed", float(wind.get("speed", 1.3)))
	mat.set_shader_parameter("wind_strength", float(wind.get("strength", 1.0)))
	mat.set_shader_parameter("gust_scale", float(wind.get("gust_scale", 0.09)))
	mat.set_shader_parameter("seed", float(seed_value % 1000))
	mat.set_shader_parameter("max_blades", max_blades)
	mat.set_shader_parameter("max_flowers", max_flowers)
	var water: Dictionary = data.get("water", {})
	mat.set_shader_parameter("bank_width", float(water.get("bank_width", 0.1)))
	var bdata: Dictionary = data.get("buildings", {})
	mat.set_shader_parameter("apron_slot", int(kind_slots.get(str(bdata.get("apron_kind", "")), 0)))
	mat.set_shader_parameter("apron", float(bdata.get("apron", 0.28)))
	mat.set_shader_parameter("ao", float(bdata.get("contact_shade", 0.3)))
	var sd: Array = bdata.get("shadow_dir", [0.6, -1.0])
	mat.set_shader_parameter("shadow_dir", Vector2(float(sd[0]), float(sd[1])))
	mat.set_shader_parameter("shadow_len", float(bdata.get("shadow_length", 1.5)))
	mat.set_shader_parameter("shadow", float(bdata.get("shadow", 0.28)))
	# Weather palettes and street lamps.
	var wcol: Dictionary = data.get("weather", {})
	var snow_pal := PackedColorArray()
	for hx in wcol.get("snow", ["#5a6a8c", "#7d8fb0", "#a3b4cf", "#c8d5e6", "#e6eef7", "#ffffff"]):
		snow_pal.append(Color(str(hx)))
	var ice_pal := PackedColorArray()
	for hx in wcol.get("ice", ["#6f93ab", "#8fb3c9", "#a9c8da", "#c4dce8", "#dcebf2", "#f4fbff"]):
		ice_pal.append(Color(str(hx)))
	mat.set_shader_parameter("snow_pal", snow_pal)
	mat.set_shader_parameter("ice_pal", ice_pal)
	var puddle := 0
	for kid in kind_slots:
		if str(kinds[kid].get("type", "")) == "water":
			puddle = kind_slots[kid]
			break
	mat.set_shader_parameter("puddle_slot", puddle)
	var lamps := PackedVector4Array()
	lamps.resize(24)
	var lcfg: Dictionary = DB.vegetation.get("lamps", {})
	var n := 0
	for l in plan.get("lamps", []):
		if n >= 24:
			break
		var lp: Vector2 = l["light"]
		lamps[n] = Vector4(lp.x, lp.y, float(lcfg.get("radius", 2.6)), 0.0)
		n += 1
	mat.set_shader_parameter("lamps", lamps)
	mat.set_shader_parameter("lamp_count", n)
	var lc := Color(str(lcfg.get("color", "#ffc870")))
	mat.set_shader_parameter("lamp_color", Vector3(lc.r, lc.g, lc.b))
	mat.set_shader_parameter("palette", palette)
	mat.set_shader_parameter("kind_a", ka)
	mat.set_shader_parameter("kind_b", kb)
	var fl := PackedColorArray()
	var fc: Array = data.get("flower_colors", ["#f5d76e", "#f19bb5", "#ffffff", "#b49cf0"])
	for i in 4:
		fl.append(Color(str(fc[i % fc.size()])))
	mat.set_shader_parameter("flower_colors", fl)
	material = mat

	var left := Iso.to_screen(Vector2(0, h - 1)).x - Iso.TILE_W * 0.5
	var right := Iso.to_screen(Vector2(w - 1, 0)).x + Iso.TILE_W * 0.5
	var bottom := Iso.to_screen(Vector2(w - 1, h - 1)).y + Iso.TILE_H * 0.5
	bounds = Rect2(left - MARGIN, -Iso.TILE_H * 0.5 - MARGIN, right - left + MARGIN * 2.0, bottom + Iso.TILE_H * 0.5 + MARGIN * 2.0)
	queue_redraw()


static func _flag(flags: Array, x: int, y: int, w: int, h: int, bit: int) -> void:
	if x >= 0 and y >= 0 and x < w and y < h:
		flags[y][x] = int(flags[y][x]) | bit


func _draw() -> void:
	if visible:
		draw_rect(bounds, Color.WHITE)
