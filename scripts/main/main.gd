extends Node2D
## Top-level scene. Launcher holds a direct Board reference (grid queries
## need to be synchronous); Board and Launcher both use GameManager only
## for cross-cutting state (piece queue, score).


func _unhandled_input(event: InputEvent) -> void:
	# Bonus desktop shortcut only -- the primary path is the Main Menu
	# button on the Game Over screen (see hud.gd), which does the same
	# navigation. Reset itself happens on the menu's Play button, not here.
	if GameManager.is_game_over and event is InputEventKey \
			and event.pressed and event.keycode == KEY_R:
		get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn")
