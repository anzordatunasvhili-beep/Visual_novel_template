extends "res://scripts/ui/panel_base.gd"
## Generic menu: optional header widget, text, and a list of options.
## Each option: {"label", "callback": Callable, "disabled": bool, "tooltip", "detail"}.
## Selecting an enabled option closes the panel and then runs the callback.

var text := ""
var options: Array = []
var header: Control = null
var keep_open := false


func _init(p_title := "", p_text := "", p_options: Array = [], p_size := Vector2(560, 420)) -> void:
	text = p_text
	options = p_options
	super(p_title, p_size)


func auto_refresh() -> bool:
	return false


func build() -> void:
	if header != null:
		if header.get_parent() != null:
			header.get_parent().remove_child(header)
		body.add_child(header)
	if text != "":
		var l := UI.label(text, 15)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size.x = panel_size.x - 40
		body.add_child(l)
	var list := scroll_list()
	for o in options:
		var row := VBoxContainer.new()
		list.add_child(row)
		var b := UI.button(str(o.get("label", "?")), _choose.bind(o), bool(o.get("disabled", false)), str(o.get("tooltip", "")))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(b)
		if str(o.get("detail", "")) != "":
			var d := UI.label("   " + str(o["detail"]), 13, UI.MUTED)
			d.autowrap_mode = TextServer.AUTOWRAP_WORD
			d.custom_minimum_size.x = panel_size.x - 60
			row.add_child(d)


func _choose(o: Dictionary) -> void:
	var cb: Callable = o.get("callback", Callable())
	if not keep_open:
		close()
	if cb.is_valid():
		cb.call()
