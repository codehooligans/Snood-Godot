extends Control
## Entry-point screen (run/main_scene). Two pages toggled by visibility --
## the main menu buttons, and a placeholder Settings page -- rather than
## separate scenes, since Settings has no real content yet.

@onready var menu_page: Control = $MenuPage
@onready var settings_page: Control = $SettingsPage


func _ready() -> void:
	$MenuPage/PlayButton.pressed.connect(_on_play_pressed)
	$MenuPage/SettingsButton.pressed.connect(_on_settings_pressed)
	$MenuPage/QuitButton.pressed.connect(_on_quit_pressed)
	$SettingsPage/BackButton.pressed.connect(_on_back_pressed)


func _on_play_pressed() -> void:
	# GameManager is an autoload -- it persists across scene changes, so a
	# fresh run has to be reset explicitly here rather than relying on
	# Main.tscn reloading to clear old state (score, level, game-over, etc).
	GameManager.reset_game()
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")


func _on_settings_pressed() -> void:
	menu_page.visible = false
	settings_page.visible = true


func _on_back_pressed() -> void:
	settings_page.visible = false
	menu_page.visible = true


func _on_quit_pressed() -> void:
	get_tree().quit()
