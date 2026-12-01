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
	list.add_theme_constant_override("separation", 8)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	for o in options:
		var lbl := str(o.get("label", "?"))
		# Plain exits (Leave / Cancel / Close / Back) are a small button at the bottom.
		if lbl in EXIT_LABELS and str(o.get("detail", "")) == "":
			footer.add_child(UI.button(lbl, _choose.bind(o), bool(o.get("disabled", false))))
			continue
		list.add_child(_option_card(o))
	if footer.get_child_count() > 0:
		body.add_child(footer)


const EXIT_LABELS := ["Leave", "Cancel", "Close", "Back", "Never mind", "Nevermind", "Resume"]


## An option as a paper card: title, description lines, and the "a · b · c"
## detail line as small chips. Click anywhere on the card.
func _option_card(o: Dictionary) -> Control:
	var disabled := bool(o.get("disabled", false))
	var card := UI.paper("panel_card", 8)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var title := UI.label(str(o.get("label", "?")), 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD
	head.add_child(title)
	if not disabled:
		head.add_child(UI.icon("cursor_hand", 18))
	for line in str(o.get("detail", "")).strip_edges().split("\n", false):
		line = line.strip_edges()
		if line == "":
			continue
		if " · " in line:
			var chips := HFlowContainer.new()
			chips.add_theme_constant_override("h_separation", 6)
			chips.add_theme_constant_override("v_separation", 4)
			v.add_child(chips)
			for part in line.split(" · ", false):
				chips.add_child(UI.chip(part.strip_edges()))
		else:
			var bad := line.begins_with("✗")
			var d := UI.label(line.trim_prefix("✗").strip_edges() if bad else line, 14, UI.BAD if bad else UI.MUTED)
			d.autowrap_mode = TextServer.AUTOWRAP_WORD
			d.custom_minimum_size.x = panel_size.x - 90
			v.add_child(d)
	UI.pass_mouse(card)
	UI.clickable(card, _choose.bind(o), disabled, str(o.get("tooltip", "")))
	return card


func _choose(o: Dictionary) -> void:
	var cb: Callable = o.get("callback", Callable())
	if not keep_open:
		close()
	if cb.is_valid():
		cb.call()
