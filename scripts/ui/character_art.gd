extends RefCounted
## Draws characters from their base model + clothing layers.
##
## If real art exists (character "portrait"/"iso_sprite" and per-item "layers"
## textures), the textures are stacked in slot order. Otherwise a colored
## placeholder is drawn: a circle token in the isometric world and a simple
## silhouette for visual-novel portraits. Clothing colors come from the item
## definitions, so changing clothes is visible immediately even without art.

const LAYER_ORDER := ["base", "hair", "lower", "shoes", "upper", "outfit", "accessory", "gear", "hat"]


static func char_color(id: String) -> Color:
	return Color(str(DB.character(id).get("color", "#cccccc")))


static func item_color(item_id: String) -> Color:
	return Color(str(DB.item(item_id).get("color", "#888888")))


static func slot_item(id: String, slot: String) -> String:
	return str(Game.equipped(id).get(slot, ""))


## Texture for a clothing item layer on a given model. Items may give either a
## single "layer" path or per-model paths in "layers": {"elf_f": "..."}.
static func layer_texture(item_id: String, model: String, kind: String) -> Texture2D:
	var it: Dictionary = DB.item(item_id)
	var layers = it.get(kind + "_layers", {})
	if typeof(layers) == TYPE_DICTIONARY and layers.has(model):
		return Assets.texture(str(layers[model]))
	return Assets.texture(str(it.get(kind + "_layer", "")))


# --- Isometric token ----------------------------------------------------------

static func draw_token(ci: CanvasItem, id: String, center: Vector2, r: float) -> void:
	var def: Dictionary = DB.character(id)
	var model := Game.model_id(id)
	var sprite := Assets.texture(str(def.get("iso_sprite", "")))
	if sprite != null:
		ci.draw_texture(sprite, center - Vector2(sprite.get_width() * 0.5, sprite.get_height() - r))
		for slot in LAYER_ORDER:
			var item_id := slot_item(id, slot)
			if item_id == "":
				continue
			var t := layer_texture(item_id, model, "iso")
			if t != null:
				ci.draw_texture(t, center - Vector2(t.get_width() * 0.5, t.get_height() - r))
		return
	var base := char_color(id)
	var body := base
	var upper := slot_item(id, "outfit")
	if upper == "":
		upper = slot_item(id, "upper")
	if upper != "":
		body = item_color(upper)
	ci.draw_circle(center, r + 1.5, Color(0.08, 0.06, 0.1, 0.85))
	ci.draw_circle(center, r, body)
	ci.draw_circle(center, r * 0.58, base)
	var lower := slot_item(id, "lower")
	if lower != "" and slot_item(id, "outfit") == "":
		ci.draw_arc(center, r * 0.82, PI * 0.15, PI * 0.85, 12, item_color(lower), r * 0.32)
	var hat := slot_item(id, "hat")
	if hat != "":
		ci.draw_circle(center + Vector2(0, -r * 0.95), r * 0.42, item_color(hat))
	var acc := slot_item(id, "accessory")
	if acc != "":
		ci.draw_circle(center + Vector2(r * 0.85, -r * 0.2), r * 0.22, item_color(acc))
	var shoes := slot_item(id, "shoes")
	if shoes != "":
		ci.draw_circle(center + Vector2(-r * 0.35, r * 0.95), r * 0.18, item_color(shoes))
		ci.draw_circle(center + Vector2(r * 0.35, r * 0.95), r * 0.18, item_color(shoes))
	if slot_item(id, "outfit") != "":
		ci.draw_arc(center, r + 3.0, 0, TAU, 24, item_color(slot_item(id, "outfit")).lightened(0.4), 1.5)


# --- Visual novel portrait --------------------------------------------------------

## Portrait image for an expression ("" = default). Characters list extra
## faces in "expressions": {"angry": "characters/x/portrait_angry.png"}; an
## unknown or missing expression falls back to the default portrait.
static func portrait_texture(id: String, expression := "") -> Texture2D:
	var def: Dictionary = DB.character(id)
	if expression != "":
		var ex = def.get("expressions", {})
		if typeof(ex) == TYPE_DICTIONARY and ex.has(expression):
			var t := Assets.texture(str(ex[expression]))
			if t != null:
				return t
	return Assets.texture(str(def.get("portrait", "")))


## Draws a full-body portrait inside rect. Returns nothing; callers redraw on
## Events.appearance_changed.
## face_toward ("left"/"right"/""): mirror the art when the character's
## "portrait_facing" points the other way, so speakers look at each other.
static func draw_portrait(ci: CanvasItem, rect: Rect2, id: String, expression := "", face_toward := "") -> void:
	if str(DB.cfg("portrait_mode", "layered")) == "layered":
		# Paper-doll portraits from assets/portraits/<id>/ (see scripts/ui/layered_art.gd);
		# characters without art yet show the blank image.
		var LayeredArt = load("res://scripts/ui/layered_art.gd")
		var facing := str(DB.character(id).get("portrait_facing", ""))
		var flip := facing != "" and face_toward != "" and facing != face_toward
		var layers: Array = LayeredArt.portrait_layers(id, expression)
		if layers.is_empty() and LayeredArt.blank() != null:
			layers = [LayeredArt.blank()]
		LayeredArt.draw_layers(ci, layers, rect, flip)
		return
	var model := Game.model_id(id)
	var base_tex := portrait_texture(id, expression)
	if base_tex != null:
		var facing := str(DB.character(id).get("portrait_facing", ""))
		var flip := facing != "" and face_toward != "" and facing != face_toward
		_draw_fitted(ci, base_tex, rect, flip)
		for slot in LAYER_ORDER:
			var item_id := slot_item(id, slot)
			if item_id != "":
				var t := layer_texture(item_id, model, "portrait")
				if t != null:
					_draw_fitted(ci, t, rect, flip)
		return
	_draw_silhouette(ci, rect, id)


static func _draw_fitted(ci: CanvasItem, tex: Texture2D, rect: Rect2, flip := false) -> void:
	var ts := tex.get_size()
	var s := minf(rect.size.x / ts.x, rect.size.y / ts.y)
	var size := ts * s
	var dest := Rect2(rect.position + Vector2((rect.size.x - size.x) * 0.5, rect.size.y - size.y), size)
	if flip:
		ci.draw_set_transform(Vector2(dest.position.x * 2.0 + dest.size.x, 0.0), 0.0, Vector2(-1, 1))
	ci.draw_texture_rect(tex, dest, false)
	if flip:
		ci.draw_set_transform(Vector2.ZERO)


static func _draw_silhouette(ci: CanvasItem, rect: Rect2, id: String) -> void:
	var def: Dictionary = DB.character(id)
	var p: Dictionary = Game.model_of(id).get("portrait", {})
	var wmul := float(p.get("width", 1.0))
	var hmul := float(p.get("height", 1.0))
	var head_mul := float(p.get("head", 1.0))
	var skin := Color(str(def.get("skin", "#e9c9a8")))
	var hair_col := Color(str(def.get("hair_color", "#4a3326")))
	var base := char_color(id)
	var under := base.darkened(0.35)
	var outline := Color(0.05, 0.04, 0.08, 0.9)

	var H := rect.size.y * 0.94 * hmul
	H = minf(H, rect.size.y)
	var cx := rect.position.x + rect.size.x * 0.5
	var feet_y := rect.position.y + rect.size.y - 4.0
	var top := feet_y - H
	var W := H * 0.36 * wmul
	var head_r := H * 0.075 * head_mul
	var head_c := Vector2(cx, top + head_r + 4.0)
	var neck_y := head_c.y + head_r
	var shoulder_y := neck_y + H * 0.03
	var waist_y := top + H * 0.52
	var hip_y := top + H * 0.58
	var knee_y := top + H * 0.78
	var ankle_y := feet_y - H * 0.04

	# Soft ground shadow
	ci.draw_colored_polygon(_ellipse(Vector2(cx, feet_y - 2), Vector2(W * 0.7, H * 0.025)), Color(0, 0, 0, 0.35))

	# Legs
	var leg_w := W * 0.2
	var lower := slot_item(id, "lower")
	var outfit := slot_item(id, "outfit")
	var leg_col := item_color(lower) if lower != "" else under
	for side in [-1, 1]:
		var lx: float = cx + side * W * 0.14
		ci.draw_rect(Rect2(lx - leg_w * 0.5, hip_y - 4, leg_w, ankle_y - hip_y + 4), leg_col)
	# Hips
	ci.draw_rect(Rect2(cx - W * 0.33, waist_y, W * 0.66, hip_y - waist_y + 6), leg_col)

	# Shoes
	var shoes := slot_item(id, "shoes")
	var shoe_col := item_color(shoes) if shoes != "" else skin.darkened(0.2)
	for side in [-1, 1]:
		var sx: float = cx + side * W * 0.15
		ci.draw_colored_polygon(_ellipse(Vector2(sx + side * 4, ankle_y + 4), Vector2(leg_w * 0.75, H * 0.022)), shoe_col)

	# Hair (drawn early so long hair falls behind the shoulders)
	var hair := slot_item(id, "hair")
	var hc := item_color(hair) if hair != "" else hair_col
	if str(p.get("hair", "short")) == "long":
		ci.draw_colored_polygon(PackedVector2Array([
			head_c + Vector2(-head_r * 1.05, -head_r * 0.3), head_c + Vector2(head_r * 1.05, -head_r * 0.3),
			Vector2(cx + W * 0.42, shoulder_y + H * 0.14), Vector2(cx - W * 0.42, shoulder_y + H * 0.14),
		]), hc.darkened(0.1))

	# Arms (skin), sleeves come from the upper layer
	var upper := slot_item(id, "upper")
	var torso_col := item_color(upper) if upper != "" else under.lightened(0.1)
	var arm_w := W * 0.15
	for side in [-1, 1]:
		var ax: float = cx + side * (W * 0.5 + arm_w * 0.3)
		ci.draw_rect(Rect2(ax - arm_w * 0.5, shoulder_y + 4, arm_w, waist_y - shoulder_y + H * 0.06), skin)
		ci.draw_circle(Vector2(ax, waist_y + H * 0.065), arm_w * 0.6, skin)
		ci.draw_rect(Rect2(ax - arm_w * 0.55, shoulder_y + 2, arm_w * 1.1, (waist_y - shoulder_y) * 0.45), torso_col.darkened(0.08))

	# Torso
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(cx - W * 0.5, shoulder_y), Vector2(cx + W * 0.5, shoulder_y),
		Vector2(cx + W * 0.35, waist_y + 6), Vector2(cx - W * 0.35, waist_y + 6),
	]), torso_col)

	# Full dance outfit drawn over torso + legs as a flowing silhouette
	if outfit != "":
		var oc := item_color(outfit)
		ci.draw_colored_polygon(PackedVector2Array([
			Vector2(cx - W * 0.46, shoulder_y + 2), Vector2(cx + W * 0.46, shoulder_y + 2),
			Vector2(cx + W * 0.33, waist_y), Vector2(cx + W * 0.62, knee_y + H * 0.06),
			Vector2(cx - W * 0.62, knee_y + H * 0.06), Vector2(cx - W * 0.33, waist_y),
		]), oc)
		ci.draw_line(Vector2(cx - W * 0.33, waist_y), Vector2(cx + W * 0.33, waist_y), oc.lightened(0.35), 3.0)

	# Neck + head
	ci.draw_rect(Rect2(cx - head_r * 0.35, neck_y - 4, head_r * 0.7, shoulder_y - neck_y + 6), skin)
	if str(p.get("ears", "")) == "pointed":
		for side in [-1, 1]:
			ci.draw_colored_polygon(PackedVector2Array([
				head_c + Vector2(side * head_r * 0.8, -head_r * 0.1),
				head_c + Vector2(side * head_r * 1.9, -head_r * 0.9),
				head_c + Vector2(side * head_r * 0.85, head_r * 0.35),
			]), skin)
	ci.draw_circle(head_c, head_r, skin)
	ci.draw_arc(head_c, head_r, 0, TAU, 32, outline, 1.5)
	if str(p.get("hair", "short")) != "none":
		ci.draw_arc(head_c + Vector2(0, -head_r * 0.15), head_r * 0.92, PI, TAU, 16, hc, head_r * 0.55)
	# Simple face so the placeholder still feels like a person
	ci.draw_circle(head_c + Vector2(-head_r * 0.35, head_r * 0.05), head_r * 0.09, outline)
	ci.draw_circle(head_c + Vector2(head_r * 0.35, head_r * 0.05), head_r * 0.09, outline)
	ci.draw_arc(head_c + Vector2(0, head_r * 0.35), head_r * 0.25, 0.2, PI - 0.2, 8, outline, 1.5)

	# Accessory: a pendant at the collar
	var acc := slot_item(id, "accessory")
	if acc != "":
		var ac := item_color(acc)
		var pc := Vector2(cx, shoulder_y + H * 0.05)
		ci.draw_colored_polygon(PackedVector2Array([pc + Vector2(0, -7), pc + Vector2(7, 0), pc + Vector2(0, 7), pc + Vector2(-7, 0)]), ac)

	# Gear held at the side
	var gear := slot_item(id, "gear")
	if gear != "":
		var gx := cx + W * 0.5 + arm_w * 0.3
		ci.draw_line(Vector2(gx, waist_y - H * 0.08), Vector2(gx + 6, waist_y + H * 0.2), item_color(gear), 5.0)

	# Hat on top
	var hat := slot_item(id, "hat")
	if hat != "":
		var hcol := item_color(hat)
		var brim_y := head_c.y - head_r * 0.55
		ci.draw_colored_polygon(_ellipse(Vector2(cx, brim_y), Vector2(head_r * 1.45, head_r * 0.28)), hcol.darkened(0.1))
		if str(DB.item(hat).get("hat_shape", "cap")) == "pointed":
			ci.draw_colored_polygon(PackedVector2Array([
				Vector2(cx - head_r * 0.8, brim_y), Vector2(cx + head_r * 0.8, brim_y), Vector2(cx + head_r * 0.3, brim_y - head_r * 2.4),
			]), hcol)
		else:
			ci.draw_rect(Rect2(cx - head_r * 0.75, brim_y - head_r * 0.7, head_r * 1.5, head_r * 0.75), hcol)


static func _ellipse(c: Vector2, r: Vector2, n := 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts
