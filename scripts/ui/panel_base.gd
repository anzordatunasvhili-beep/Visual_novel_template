extends PanelContainer
## Base for centered modal windows: title bar, close button, body container.
## Escape closes. Subclasses fill `body` in build() and call rebuild() to refresh.

const UI = preload("res://scripts/ui/ui_theme.gd")

signal closed

var title := ""
var panel_size := Vector2(720, 480)
var body: VBoxContainer
var _title_label: Label


func _init(p_title := "", p_size := Vector2(720, 480)) -> void:
	title = p_title
	panel_size = p_size


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -panel_size.x * 0.5
	offset_right = panel_size.x * 0.5
	offset_top = -panel_size.y * 0.5
	offset_bottom = panel_size.y * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP
	UI.pixel(self)
	add_theme_stylebox_override("panel", UI.style("panel_page", 14))
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	add_child(outer)
	# Title on a navy ribbon, centred; the pixel cross closes.
	var head := HBoxContainer.new()
	outer.add_child(head)
	var lspace := Control.new()
	lspace.custom_minimum_size.x = 30
	head.add_child(lspace)
	var mid := CenterContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(mid)
	var ban := UI.banner(title, "navy", 21)
	ban.custom_minimum_size.x = 220
	mid.add_child(ban)
	_title_label = ban.get_child(0)
	head.add_child(UI.close_button(close))
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	outer.add_child(body)
	Events.inventory_changed.connect(_on_state_changed)
	Events.stats_changed.connect(_on_state_changed)
	Events.money_changed.connect(_on_money_changed)
	Events.appearance_changed.connect(_on_appearance_changed)
	Events.relationship_changed.connect(_on_appearance_changed)
	rebuild()


func set_title(t: String) -> void:
	title = t
	if _title_label:
		_title_label.text = t


func rebuild() -> void:
	UI.clear(body)
	build()


## Override in subclasses.
func build() -> void:
	pass


## Override to opt out of automatic rebuilds.
func auto_refresh() -> bool:
	return true


var _refresh_queued := false

func _on_state_changed() -> void:
	if auto_refresh() and not _refresh_queued:
		_refresh_queued = true
		call_deferred("_do_refresh")


func _on_money_changed(_m: int) -> void:
	_on_state_changed()


func _on_appearance_changed(_id: String) -> void:
	_on_state_changed()


func _do_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree():
		rebuild()


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func scroll_list() -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	sc.add_child(v)
	return v
