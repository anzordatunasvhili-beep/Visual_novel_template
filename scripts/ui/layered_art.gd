extends RefCounted
## Layered character art (paper doll): one base body per character plus a
## layer per clothing item, all drawn on the SAME canvas size so they stack
## without offsets. Used for dialogue portraits and for the dance stage.
##
## Dialogue portraits  (assets/portraits/<char>/)
##   body.png              base body in neutral underwear
##   face_<expr>.png       optional expression layer (face_default.png for the usual face)
##   <item_id>.png         clothing layer, e.g. silk_vest.png, ballet_slippers.png
##
## Dance animations    (assets/dance_art/<move_id>/)
##   <char>_body_<n>.png         base body, frame n = 0, 1, 2 ...
##   <char>_<item_id>_<n>.png    clothing layer for that frame
##   <move_id>_miss/             optional folder used when the move is missed
##   idle/                       loop shown between moves
##   <char> is the character id ("player", "lirael", ...).
## data/dance_art.json can set per move {"fps": 6, "order": ["lirael", "player"]}
## (back to front). Missing layers are skipped: the body shows instead.

const CharacterArt = preload("res://scripts/ui/character_art.gd")
const PORTRAITS := "res://assets/portraits/"
const DANCE := "res://assets/dance_art/"
const BLANK := "res://assets/portraits/blank.png"
const MAX_FRAMES := 48

static var _cache := {}


static func tex(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var t: Texture2D = null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			t = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null:
			t = ImageTexture.create_from_image(img)
	_cache[path] = t
	return t


static func clear_cache() -> void:
	_cache.clear()


static func blank() -> Texture2D:
	return tex(BLANK)


## Clothing item ids a character wears, back to front.
static func worn_items(char_id: String) -> Array:
	var out: Array = []
	for slot in CharacterArt.LAYER_ORDER:
		var item := CharacterArt.slot_item(char_id, slot)
		if item != "":
			out.append(item)
	return out


## Standard expression code for a name used in a scene ("default", "pensive" ...),
## see data/expressions.json.
static func expression_code(name: String) -> String:
	var n := name.strip_edges().to_lower()
	if n == "":
		return "neutral"
	return str(DB.expressions.get("aliases", {}).get(n, n))


## The face file for an expression, following the fallback chain
## (teary_joy -> excited -> smile -> neutral); null means "just the body".
static func face_texture(dir: String, expression: String) -> Texture2D:
	var code := expression_code(expression)
	var codes: Dictionary = DB.expressions.get("codes", {})
	var guard := 0
	while code != "" and code != "neutral" and guard < 8:
		var t := tex(dir + "face_%s.png" % code)
		if t != null:
			return t
		code = str(codes.get(code, {}).get("fallback", "neutral"))
		guard += 1
	return null


## Portrait layers for a character, back to front; [] when they have no body art yet.
## Characters with "faces_replace_body": true have full-bust expression images:
## the face replaces the body instead of going on top of it.
static func portrait_layers(char_id: String, expression := "", root := PORTRAITS) -> Array:
	var dir := root + char_id + "/"
	var body := tex(dir + "body.png")
	if body == null:
		return []
	var out: Array = [body]
	var face := face_texture(dir, expression)
	if face != null:
		if bool(DB.character(char_id).get("faces_replace_body", false)):
			out = [face]
		else:
			out.append(face)
	for item in worn_items(char_id):
		var t := tex(dir + str(item) + ".png")
		if t != null:
			out.append(t)
	return out


## Frames of a dance move for the given characters (back to front by default:
## partner, then player). Returns {"frames": [[Texture2D...], ...], "fps": float}
## with no frames when no art exists for that move.
static func dance_frames(move_id: String, chars: Array, root := DANCE) -> Dictionary:
	var cfg: Dictionary = DB.cfg("dance_art", {}).get(move_id, {}) if typeof(DB.cfg("dance_art", {})) == TYPE_DICTIONARY else {}
	var order: Array = cfg.get("order", chars)
	var dir := root + move_id + "/"
	var frames: Array = []
	for n in MAX_FRAMES:
		var layers: Array = []
		var any_body := false
		for c in order:
			var cid := str(c)
			if not cid in chars:
				continue
			var body := tex(dir + "%s_body_%d.png" % [cid, n])
			if body == null:
				continue
			any_body = true
			layers.append(body)
			for item in worn_items(cid):
				var t := tex(dir + "%s_%s_%d.png" % [cid, item, n])
				if t != null:
					layers.append(t)
		if not any_body:
			break
		frames.append(layers)
	return {"frames": frames, "fps": float(cfg.get("fps", 6.0))}


## Draws stacked layers fitted into rect (bottom-centred, aspect kept).
static func draw_layers(ci: CanvasItem, layers: Array, rect: Rect2, flip := false, modulate := Color.WHITE) -> void:
	if layers.is_empty():
		return
	var ts: Vector2 = (layers[0] as Texture2D).get_size()
	var s := minf(rect.size.x / ts.x, rect.size.y / ts.y)
	var size := ts * s
	var dest := Rect2(rect.position + Vector2((rect.size.x - size.x) * 0.5, rect.size.y - size.y), size)
	if flip:
		ci.draw_set_transform(Vector2(dest.position.x * 2.0 + dest.size.x, 0.0), 0.0, Vector2(-1, 1))
	for t in layers:
		ci.draw_texture_rect(t, dest, false, modulate)
	if flip:
		ci.draw_set_transform(Vector2.ZERO)
