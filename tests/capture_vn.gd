extends Node
## Screenshots of dialogue scenes with real portrait art and expressions.
##   godot --path . res://tests/capture_vn.tscn -- <output_dir>

const VNScene = preload("res://scripts/scenes/vn_scene.gd")

var out_dir := "user://captures"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	Game.new_game()
	var shots := [
		["vn_station_day", "backgrounds/station.png", "Willowmere Station", "player", "", "sera", "", "player", "(Willowmere. Last stop. A new town, a new start.)"],
		["vn_station_evening", "backgrounds/station_evening.png", "Station Platform — Evening", "player", "sad", "morwen", "pensive", "morwen", "The rails remember every song that ever rode them."],
		["vn_morwen_shout", "backgrounds/magic_shop.png", "Morwen's Curios", "player", "stern", "morwen", "shout", "morwen", "Ha! You felt that, didn't you? That's rhythm magic."],
		["vn_theo_smug", "backgrounds/town_square.png", "Town Square", "player", "smug", "morwen", "annoyed", "player", "I'm {player}."],
	]
	for s in shots:
		var vn := VNScene.new()
		vn.setup({"id": "dynamic", "background": s[1], "caption": s[2], "steps": [
			{"show": s[3], "at": "left", "face": s[4] if s[4] != "" else "default"},
			{"show": s[5], "at": "right", "face": s[6] if s[6] != "" else "default"},
			{"say": s[7], "text": s[8]},
		]})
		add_child(vn)
		await _frames(30)
		if vn._typing_tween != null:
			vn._typing_tween.kill()
		vn._text.visible_ratio = 1.0
		await _frames(3)
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(s[0] + ".png"))
		vn.queue_free()
		await _frames(2)
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
