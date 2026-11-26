extends Control
## Neutral gray placeholder with a simple "image" icon and a caption.
## Used for every missing background, dance preview, portrait or icon.
## It fills whatever rect it is given, so layouts stay identical once the
## real artwork is dropped in.

var caption := ""
var subcaption := ""
var bg_color := Color(0.42, 0.42, 0.45)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	draw_placeholder(self, Rect2(Vector2.ZERO, size), caption, subcaption, bg_color)


static func draw_placeholder(ci: CanvasItem, rect: Rect2, title := "", sub := "", bg := Color(0.42, 0.42, 0.45)) -> void:
	ci.draw_rect(rect, bg)
	ci.draw_rect(rect, bg.darkened(0.25), false, 2.0)
	var s := minf(rect.size.x, rect.size.y) * 0.32
	s = clampf(s, 10.0, 140.0)
	var has_text := title != "" and rect.size.y > 60.0
	var center := rect.get_center() - Vector2(0, s * 0.25 if has_text else 0.0)
	draw_image_icon(ci, Rect2(center - Vector2(s, s * 0.75) * 0.5, Vector2(s, s * 0.75)), bg.lightened(0.45))
	if not has_text:
		return
	var font := ThemeDB.fallback_font
	var fs := int(clampf(rect.size.y * 0.06, 12.0, 26.0))
	var y := center.y + s * 0.5 + fs * 1.2
	ci.draw_string(font, Vector2(rect.position.x, y), title, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, Color(0.95, 0.95, 0.95))
	if sub != "":
		ci.draw_string(font, Vector2(rect.position.x, y + fs * 1.1), sub, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, maxi(10, int(fs * 0.65)), Color(0.85, 0.85, 0.85, 0.8))


## Classic "picture" pictogram: frame, sun and two mountains.
static func draw_image_icon(ci: CanvasItem, r: Rect2, col: Color) -> void:
	var lw := maxf(1.5, r.size.x * 0.05)
	ci.draw_rect(r, col, false, lw)
	var inner := r.grow(-lw * 1.5)
	ci.draw_circle(inner.position + Vector2(inner.size.x * 0.75, inner.size.y * 0.28), inner.size.y * 0.13, col)
	var base := inner.position.y + inner.size.y
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(inner.position.x, base),
		Vector2(inner.position.x + inner.size.x * 0.35, inner.position.y + inner.size.y * 0.35),
		Vector2(inner.position.x + inner.size.x * 0.7, base),
	]), col)
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(inner.position.x + inner.size.x * 0.45, base),
		Vector2(inner.position.x + inner.size.x * 0.72, inner.position.y + inner.size.y * 0.55),
		Vector2(inner.position.x + inner.size.x, base),
	]), col.darkened(0.1))
