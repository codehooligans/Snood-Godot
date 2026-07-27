extends Control
## Escape-key pause overlay. Pauses the SceneTree while visible so gameplay
## (Board/Launcher, ceiling-advance timers, tweens, etc.) fully freezes, not
## just visually covered -- this node has process_mode = ALWAYS (set in the
## scene) so it keeps receiving input and stays interactive while paused.

@onready var resume_button: Button = $Panel/ResumeButton
@onready var main_menu_button: Button = $Panel/MainMenuButton


func _ready() -> void:
	resume_button.pressed.connect(_on_resume_pressed)
	main_menu_button.pressed.connect(_on_main_menu_pressed)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# Don't open over the game-over/level-complete overlays -- they have
	# their own button flows already.
	if not visible and (GameManager.is_game_over or GameManager.is_level_complete):
		return
	_set_paused(not visible)
	get_viewport().set_input_as_handled()


func _set_paused(paused: bool) -> void:
	visible = paused
	get_tree().paused = paused


func _on_resume_pressed() -> void:
	_set_paused(false)


func _on_main_menu_pressed() -> void:
	# Pause state is tree-wide and persists across change_scene_to_file --
	# leaving it true here would load the main menu already frozen.
	_set_paused(false)
	get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn")
