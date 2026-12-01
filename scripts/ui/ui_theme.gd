extends RefCounted
## Builds the shared UI theme in code from the pixel-art UI kit (assets/ui,
## cut by tools/ui/build_ui.py and described by data/ui_kit.json):
## cream paper panels in navy frames, ribbon buttons, banner titles, pixel
## icons and the Pixelify Sans pixel font. Everything is 9-slice, so every
## piece can be any size. Text is dark ink on paper.
##
## Pixel art must be drawn with nearest filtering: UI roots set
## texture_filter = NEAREST (see pixel()).

# Ink and paper palette (taken from the kit).
const INK := Color("#2a2236")          # body text
const BG := Color("#14233a")           # deep navy (frames, dark bars)
const PANEL := Color("#fde4bc")        # paper
const PAPER_DARK := Color("#f0c98e")
const BORDER := Color("#14233a")
const TEXT := INK
const MUTED := Color("#7a5f55")
const ACCENT := Color("#a8473a")       # headings (brick red)
const GOLD := Color("#a66d16")         # coins
const LIGHT := Color("#fff4e0")        # text on dark ribbons
const LOVE := Color("#c4405c")
const OBEDIENCE := Color("#46689e")
const STAMINA := Color("#6b8a34")
const MANA := Color("#7656b4")
const GOOD := Color("#5e8a34")
const BAD := Color("#b8433a")
const ICON_SHADER := preload("res://shaders/ui_icon.gdshader")
const FONT_PATH := "res://assets/fonts/PixelifySans.ttf"

static var _kit: Dictionary = {}
static var _font: Font


static func kit() -> Dictionary:
	if _kit.is_empty():
		var f := FileAccess.open("res://data/ui_kit.json", FileAccess.READ)
		if f:
			_kit = JSON.parse_string(f.get_as_text()).get("pieces", {})
	return _kit


static func tex(name: String) -> Texture2D:
	var e: Dictionary = kit().get(name, {})
	if e.is_empty():
		return null
	return Assets.texture(str(e["path"]))


## A 9-slice StyleBoxTexture of a kit piece. pad: extra content margin (px).
static func style(name: String, pad := 6.0, tint := Color.WHITE) -> StyleBox:
	var e: Dictionary = kit().get(name, {})
	var t := tex(name)
	if t == null:
		return box(PANEL, BORDER, 2, 0, int(pad))
	var s := StyleBoxTexture.new()
	s.texture = t
	var m: Array = e.get("margins", [0, 0, 0, 0])
	s.texture_margin_left = m[0]
	s.texture_margin_top = m[1]
	s.texture_margin_right = m[2]
	s.texture_margin_bottom = m[3]
	s.content_margin_left = m[0] + pad
	s.content_margin_top = m[1] + pad * 0.5
	s.content_margin_right = m[2] + pad
	s.content_margin_bottom = m[3] + pad * 0.5
	s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	s.modulate_color = tint
	return s


static func font() -> Font:
	if _font == null:
		var f := FontFile.new()
		if f.load_dynamic_font(FONT_PATH) == OK:
			f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
			f.hinting = TextServer.HINTING_NONE
			f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			_font = f
	return _font


## Makes a control (and its children) draw pixel art crisply.
static func pixel(c: CanvasItem) -> void:
	c.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	var fnt := font()
	if fnt:
		t.default_font = fnt
	t.set_stylebox("panel", "PanelContainer", style("panel_page", 10))
	t.set_stylebox("panel", "Panel", style("panel_page", 0))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, style("btn_yellow", 6))
		t.set_stylebox("hover", cls, style("btn_yellow", 6, Color(1.12, 1.1, 1.06)))
		t.set_stylebox("pressed", cls, style("btn_orange", 6))
		t.set_stylebox("hover_pressed", cls, style("btn_orange", 6, Color(1.08, 1.08, 1.08)))
		t.set_stylebox("disabled", cls, style("btn_cream", 6, Color(0.82, 0.78, 0.74, 0.75)))
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, INK)
		t.set_color("font_pressed_color", cls, LIGHT)
		t.set_color("font_hover_pressed_color", cls, LIGHT)
		t.set_color("font_focus_color", cls, TEXT)
		t.set_color("font_disabled_color", cls, Color("#9a8a80"))
		t.set_constant("h_separation", cls, 6)
	# "ListButton": rows of a list (items, dance moves) - cream, gold on hover, orange when selected.
	t.add_type("ListButton")
	t.set_type_variation("ListButton", "Button")
	t.set_stylebox("normal", "ListButton", style("btn_cream", 6, Color(0.97, 0.94, 0.9)))
	t.set_stylebox("hover", "ListButton", style("btn_yellow", 6))
	t.set_stylebox("pressed", "ListButton", style("btn_orange", 6))
	t.set_stylebox("hover_pressed", "ListButton", style("btn_orange", 6, Color(1.08, 1.08, 1.08)))
	t.set_stylebox("background", "ProgressBar", box(BG, Color("#fdd179"), 2, 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(Color("#fdd179"), Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("panel", "TooltipPanel", style("panel_card", 4))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 15)
	t.set_stylebox("panel", "PopupMenu", style("panel_page", 4))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", ACCENT)
	t.set_stylebox("hover", "PopupMenu", box(PAPER_DARK, Color(0, 0, 0, 0), 0, 0, 2))
	var sep := StyleBoxLine.new()
	sep.color = Color("#d8a868")
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 8)
	# Scroll bars: a slim navy grabber on a paper track.
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, box(PAPER_DARK, Color(0, 0, 0, 0), 0, 0, 4))
		t.set_stylebox("grabber", cls, box(BG, Color(0, 0, 0, 0), 0, 0, 4))
		t.set_stylebox("grabber_highlight", cls, box(Color("#2f4a78"), Color(0, 0, 0, 0), 0, 0, 4))
		t.set_stylebox("grabber_pressed", cls, box(ACCENT, Color(0, 0, 0, 0), 0, 0, 4))
	return t


static func box(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


## Pixel-style bar: navy track with a gold rim, flat colour fill inset by the rim.
static func bar(color: Color, value: float, max_value: float, height := 12.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(80, maxf(height, 10.0))
	b.max_value = maxf(max_value, 1.0)
	b.value = value
	b.show_percentage = false
	var fill := box(color, color.lightened(0.35), 0, 0, 0)
	fill.border_width_top = 2
	fill.expand_margin_left = -2
	fill.expand_margin_right = -2
	fill.expand_margin_top = -2
	fill.expand_margin_bottom = -2
	b.add_theme_stylebox_override("fill", fill)
	return b


static func label(text: String, size := 16, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Light text with an ink outline, for text drawn straight over the world.
static func world_label(text: String, size := 15) -> Label:
	var l := label(text, size, LIGHT)
	l.add_theme_color_override("font_outline_color", INK)
	l.add_theme_constant_override("outline_size", 5)
	return l


static func button(text: String, cb: Callable, disabled := false, tooltip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.tooltip_text = tooltip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pixel(b)
	b.pressed.connect(cb)
	return b


## A pixel icon from the kit, at its kit size (or a given square size).
static func icon(name: String, size := 0.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex(name)
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if size > 0:
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.custom_minimum_size = Vector2(size, size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pixel(r)
	return r


## Square icon button: a pixel icon on a ribbon; the kit's gold "_hi" variant on hover.
static func icon_button(name: String, cb: Callable, tooltip := "", size := 44.0) -> Button:
	var b := Button.new()
	b.icon = tex(name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(size, size)
	b.add_theme_constant_override("icon_max_width", int(size - 14))
	b.tooltip_text = tooltip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pixel(b)
	var hi := tex(name + "_hi")
	if hi != null:
		b.mouse_entered.connect(func(): b.icon = hi)
		b.mouse_exited.connect(func(): b.icon = tex(name))
	b.pressed.connect(cb)
	return b


## Close button: the kit's red cross.
static func close_button(cb: Callable) -> TextureButton:
	var b := TextureButton.new()
	b.texture_normal = tex("icon_cross")
	b.texture_hover = tex("icon_cross_hi")
	b.texture_pressed = tex("icon_cross_hi")
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(30, 30)
	b.tooltip_text = "Close (Esc)"
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pixel(b)
	b.pressed.connect(cb)
	return b


## A ribbon banner with text (panel titles, headers). kind: navy / cream / orange / yellow.
static func banner(text: String, kind := "navy", size := 20) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style("banner_" + kind, 12))
	pixel(p)
	var l := label(text, size, LIGHT if kind in ["navy", "orange"] else INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## A paper panel of a given kit piece (panel_page, panel_card, panel_parchment, frame_gold ...).
static func paper(kind := "panel_page", pad := 10.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style(kind, pad))
	pixel(p)
	return p


## A small pill tag with text (details like "1.0h", "stamina -12", "own 2").
static func chip(text: String, kind := "pill_cream", color := TEXT, size := 13) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style(kind, 1))
	pixel(p)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := label(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## Makes a paper card clickable: warm highlight on hover, hand cursor, cb on click.
static func clickable(card: PanelContainer, cb: Callable, disabled := false, tooltip := "") -> void:
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.tooltip_text = tooltip
	if disabled:
		card.modulate = Color(1, 1, 1, 0.55)
		return
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal := card.get_theme_stylebox("panel")
	var hover: StyleBox = normal.duplicate()
	if hover is StyleBoxTexture:
		(hover as StyleBoxTexture).modulate_color = Color(1.06, 0.98, 0.78)
	card.mouse_entered.connect(func(): card.add_theme_stylebox_override("panel", hover))
	card.mouse_exited.connect(func(): card.add_theme_stylebox_override("panel", normal))
	card.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			cb.call())


## Children of a container stop eating the mouse (so the card gets hover / clicks).
static func pass_mouse(n: Node) -> void:
	for c in n.get_children():
		if c is Control and not (c is BaseButton):
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE if not (c as Control).tooltip_text else Control.MOUSE_FILTER_PASS
		pass_mouse(c)


## Time-of-day / weather dial texture name for an hour and weather kind.
static func dial_name(hour: int, weather: String) -> String:
	var period := "night"
	if hour >= 5 and hour < 8:
		period = "dawn"
	elif hour >= 8 and hour < 16:
		period = "day"
	elif hour >= 16 and hour < 19:
		period = "sunset"
	elif hour >= 19 and hour < 21:
		period = "evening"
	elif hour >= 1 and hour < 5:
		period = "late_night"
	var w: String = {"wind": "cloudy", "snow": "cloudy", "rain": "rain", "storm": "storm"}.get(weather, "")
	if w == "":
		return "dial_" + period
	var col := "day" if period in ["dawn", "day"] else ("sunset" if period in ["sunset", "evening"] else "night")
	return "dial_%s_%s" % [w, col]


## Pixel mouse cursors from the kit.
static func apply_cursors() -> void:
	var a := tex("cursor_arrow2")
	if a:
		Input.set_custom_mouse_cursor(a, Input.CURSOR_ARROW, Vector2(2, 2))
	var h := tex("cursor_hand")
	if h:
		Input.set_custom_mouse_cursor(h, Input.CURSOR_POINTING_HAND, Vector2(12, 1))


## An icon with shaders/ui_icon.gdshader (drop shadow, hover ring, shimmer).
## hover_source: a Control whose mouse enter / exit lights the icon (default: the icon).
static func icon_rect(path: String, size: float, magic := false, dim := false, hover_source: Control = null, sparkle := false) -> TextureRect:
	var r := TextureRect.new()
	r.texture = Assets.icon(path)
	r.custom_minimum_size = Vector2(size, size)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR     # item renders are not pixel art
	var m := ShaderMaterial.new()
	m.shader = ICON_SHADER
	m.set_shader_parameter("magic", 1.0 if magic else 0.0)
	m.set_shader_parameter("dim", 1.0 if dim else 0.0)
	m.set_shader_parameter("sparkle", 1.0 if sparkle else 0.0)
	r.material = m
	var src: Control = hover_source if hover_source != null else r
	src.mouse_entered.connect(func(): m.set_shader_parameter("hover", 1.0))
	src.mouse_exited.connect(func(): m.set_shader_parameter("hover", 0.0))
	return r


## An item's icon with its effects: shimmer for magic / quest / rare items,
## twinkling glints for items with "fx": "sparkle" (gems).
static func item_icon(it: Dictionary, size: float, dim := false) -> TextureRect:
	return icon_rect(str(it.get("icon", "")), size, item_is_magic(it), dim, null, str(it.get("fx", "")) == "sparkle")


## Item icons shimmer when the item is magical or part of a quest.
static func item_is_magic(it: Dictionary) -> bool:
	return str(it.get("category", "")) in ["magic", "quest"] or str(it.get("rarity", "common")) in ["rare", "epic", "legendary"]


static func rarity_color(rarity: String) -> Color:
	# Rarity colours darkened to read on paper.
	return {"common": INK, "uncommon": Color("#4f7a2a"), "rare": Color("#2f5fa8"),
			"epic": Color("#7a3fb0"), "legendary": Color("#b0700c")}.get(rarity, INK)


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
