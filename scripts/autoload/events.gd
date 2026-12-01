extends Node
## Global signal bus. Systems talk to each other through these signals so that
## the world, UI and scenes never need direct references to one another.

signal money_changed(amount: int)
signal stats_changed
signal inventory_changed
signal relationship_changed(char_id: String)
signal appearance_changed(char_id: String)
signal time_changed(day: int, hour: int, minute: int)
signal hour_passed(day: int, hour: int)
signal flag_changed(flag: String)
signal quest_updated(quest_id: String)
signal moves_unlocked(move_ids: Array)
signal notify(text: String)
signal map_changed(map_id: String)
signal room_changed(room_name: String)

## Requests handled by the main controller.
signal scene_requested(scene_id: String)
signal dance_requested(config: Dictionary)
signal warp_requested(map_id: String, x: int, y: int)
signal game_loaded
signal weather_changed(kind: String)


func _ready() -> void:
	_setup_input()


## Input actions are registered in code so no editor setup is needed.
func _setup_input() -> void:
	var map := {
		"move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"interact": [KEY_E], "pulse": [KEY_R], "advance": [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER],
		"open_inventory": [KEY_I], "open_wardrobe": [KEY_C], "open_stats": [KEY_K],
		"open_bonds": [KEY_B], "open_quests": [KEY_J], "quick_save": [KEY_F5], "quick_load": [KEY_F9], "weather_cycle": [KEY_F6],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
