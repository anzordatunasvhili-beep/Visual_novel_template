extends Node
## Debug capture: godot --path . res://tests/capture_one.tscn -- <out.png> <map> <x> <y> [zoom] [hour] [hover_x,hover_y]
## hover_x,hover_y: a tile; the mouse is moved onto the screen position just above it ("-" for none).
## weather: kind[,amount] e.g. snow,0.8 (amount = snow cover / wetness / ice).
const Main = preload("res://scripts/main.gd")
const Iso = preload("res://scripts/world/iso.gd")

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var m := Main.new()
	add_child(m)
	await get_tree().process_frame
	m._new_game()
	for i in 5:
		await get_tree().process_frame
	m._clear_scenes()
	Game.hour = int(a[5]) if a.size() > 5 else 12
	if OS.has_environment("CAPTURE_FLAG"):
		Game.set_flag(OS.get_environment("CAPTURE_FLAG"))
	m.world.load_map(a[1], Vector2i(int(a[2]), int(a[3])))
	m.world.camera.zoom = Vector2.ONE * (float(a[4]) if a.size() > 4 else 1.3)
	for i in 10:
		await get_tree().process_frame
	m._clear_scenes()
	for i in 20:
		await get_tree().process_frame
	if a.size() > 7:
		var wv := a[7].split(",")
		Weather.set_weather(wv[0], true)
		var amt := float(wv[1]) if wv.size() > 1 else 1.0
		if wv[0] == "snow":
			Weather.snow = amt
			Weather.freeze = amt
		elif wv[0] in ["rain", "storm"]:
			Weather.wet = amt
	if a.size() > 6 and a[6] != "-":
		var hv := a[6].split(",")
		var wp := Iso.to_screen(Vector2(float(hv[0]), float(hv[1]))) + Vector2(0, -30)
		get_viewport().warp_mouse(m.world.get_viewport().get_canvas_transform() * wp)
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(a[0])
	get_tree().quit()
