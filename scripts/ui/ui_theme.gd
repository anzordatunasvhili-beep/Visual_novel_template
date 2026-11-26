extends RefCounted
## Builds the shared UI theme in code (warm plum + parchment palette) so no
## theme resource has to be authored in the editor.

const BG := Color("#241c2b")
const PANEL := Color("#2e2437")
const BORDER := Color("#c9a86a")
const TEXT := Color("#f3e9d2")
const MUTED := Color("#b7a993")
const ACCENT := Color("#e6b85c")
const LOVE := Color("#e86a8a")
const OBEDIENCE := Color("#6aa8e8")
const STAMINA := Color("#7cc66b")
const MANA := Color("#a07cf0")


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	t.set_stylebox("panel", "PanelContainer", box(Color(PANEL, 0.97), BORDER, 2, 10, 12))
	t.set_stylebox("panel", "Panel", box(Color(PANEL, 0.97), BORDER, 2, 10, 0))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("normal", "Button", box(Color("#43334f"), Color("#6d5580"), 1, 6, 6))
	t.set_stylebox("hover", "Button", box(Color("#57426a"), ACCENT, 1, 6, 6))
	t.set_stylebox("pressed", "Button", box(Color("#6c5085"), ACCENT, 1, 6, 6))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), ACCENT, 1, 6, 6))
	t.set_stylebox("disabled", "Button", box(Color("#2c2433"), Color("#3d3345"), 1, 6, 6))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("#7a6f80"))
	t.set_stylebox("normal", "OptionButton", box(Color("#43334f"), Color("#6d5580"), 1, 6, 6))
	t.set_stylebox("hover", "OptionButton", box(Color("#57426a"), ACCENT, 1, 6, 6))
	t.set_stylebox("pressed", "OptionButton", box(Color("#6c5085"), ACCENT, 1, 6, 6))
	t.set_stylebox("background", "ProgressBar", box(Color("#1a141f"), Color("#4a3d55"), 1, 4, 0))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, Color(0, 0, 0, 0), 0, 4, 0))
	t.set_stylebox("panel", "TooltipPanel", box(Color("#1d1723"), BORDER, 1, 4, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("panel", "PopupMenu", box(Color("#2e2437"), BORDER, 1, 4, 4))
	return t


static func box(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


static func bar(color: Color, value: float, max_value: float, height := 12.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(80, height)
	b.max_value = maxf(max_value, 1.0)
	b.value = value
	b.show_percentage = false
	b.add_theme_stylebox_override("fill", box(color, Color(0, 0, 0, 0), 0, 4, 0))
	return b


static func label(text: String, size := 16, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, cb: Callable, disabled := false, tooltip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.tooltip_text = tooltip
	b.pressed.connect(cb)
	return b


static func rarity_color(rarity: String) -> Color:
	return Color(str(DB.cfg("rarity_colors", {}).get(rarity, "#d8d2c4")))


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
