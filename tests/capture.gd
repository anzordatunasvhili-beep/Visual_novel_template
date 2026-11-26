extends Node
## Renders screenshots of key screens (for visual checks / documentation).
##   godot --path . res://tests/capture.tscn -- <output_dir>

const Main = preload("res://scripts/main.gd")
const WardrobePanel = preload("res://scripts/ui/wardrobe_panel.gd")

var out_dir := "user://captures"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var m := Main.new()
	add_child(m)
	await _frames(10)
	await _shot("01_title")
	m._new_game()
	await _frames(20)
	await _shot("02_prologue_vn")
	m._clear_scenes()
	Game.hour = 12
	m.world.load_map("town", Vector2i(19, 9))
	await _frames(30)
	await _shot("03_town")
	m.world.load_map("dance_hall", Vector2i(7, 7))
	Game.hour = 10
	m.world.load_map("dance_hall", Vector2i(7, 7))
	await _frames(20)
	await _shot("04_dance_hall")
	m._clear_scenes()
	await _frames(3)
	Game.meet("lirael")
	m.play_dance({"partner": "lirael"})
	await _frames(20)
	var d = m.scene_stack[0]
	d._select("romantic_waltz")
	await _frames(10)
	await _shot("05_dance_preview")
	d._select("box_step")
	d._perform()
	await _frames(25)
	await _shot("06_dance_timing")
	m._clear_scenes()
	await _frames(5)
	m.open_panel(WardrobePanel.new("player"))
	await _frames(10)
	await _shot("07_wardrobe")
	m._close_panels()
	Game.set_flag("met_borrik")
	Game.meet("borrik")
	Game.hour = 14
	m.world.load_map("orchard", Vector2i(13, 8))
	await _frames(10)
	m._clear_scenes()
	await _frames(20)
	await _shot("08_orchard")
	Game.set_flag("restored_orchard")
	m.world.load_map("orchard", Vector2i(13, 8))
	await _frames(10)
	m._clear_scenes()
	await _frames(20)
	await _shot("09_orchard_restored")
	m.world.camera.zoom = Vector2(3, 3)
	m.world.load_map("town", Vector2i(19, 19))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("10_town_closeup")
	m.world.camera.zoom = Vector2(2.5, 2.5)
	m.world.load_map("town", Vector2i(20, 3))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("11_rail_closeup")
	m.world.load_map("town", Vector2i(10, 3))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("12_train_closeup")
	m.world.camera.zoom = Vector2(1.3, 1.3)
	m.world.load_map("town", Vector2i(16, 9))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("13_town_buildings")
	Game.hour = 22
	m.world.load_map("town", Vector2i(16, 9))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("14_town_night")
	Game.hour = 12
	m.world.camera.zoom = Vector2(2.0, 2.0)
	m.world.load_map("town", Vector2i(27, 19))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("15_pond")
	m.world.load_map("town", Vector2i(16, 25))
	await _frames(10)
	m._clear_scenes()
	await _frames(30)
	await _shot("16_building_base")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
