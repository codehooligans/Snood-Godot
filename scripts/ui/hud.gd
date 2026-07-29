extends Control
## Displays score, level, and the on-deck piece color; shows the game-over
## and level-complete banners. Purely a GameManager signal listener -- holds
## no game state.

@onready var level_label: Label = $LevelLabel
@onready var drops_remaining_label: Label = $DropsRemainingLabel
@onready var next_drop_label: Label = $NextDropLabel
@onready var score_label: Label = $ScoreLabel
@onready var active_modifiers_label: Label = $ActiveModifiersLabel
@onready var next_icon: TextureRect = $NextContainer/NextIcon
@onready var next_name_label: Label = $NextContainer/NextNameLabel
@onready var game_over_label: Label = $GameOverLabel
@onready var main_menu_button: Button = $MainMenuButton
@onready var level_complete_label: Label = $LevelCompleteLabel
@onready var next_level_preview_label: Label = $NextLevelPreviewLabel
@onready var card_choices: HBoxContainer = $CardChoices
@onready var card_buttons: Array[Button] = [
	$CardChoices/Card1Button, $CardChoices/Card2Button, $CardChoices/Card3Button,
]

var _offered_cards: Array[Card] = []


func _ready() -> void:
	GameManager.score_changed.connect(_on_score_changed)
	GameManager.piece_queue_changed.connect(_on_piece_queue_changed)
	GameManager.game_over.connect(_on_game_over)
	GameManager.level_complete.connect(_on_level_complete)
	GameManager.game_reset.connect(_on_game_reset)
	GameManager.shots_until_ceiling_changed.connect(_on_shots_until_ceiling_changed)
	GameManager.drops_remaining_changed.connect(_on_drops_remaining_changed)
	for i in range(card_buttons.size()):
		card_buttons[i].pressed.connect(_on_card_button_pressed.bind(i))
	main_menu_button.pressed.connect(_on_main_menu_pressed)
	_on_score_changed(GameManager.score)
	_on_piece_queue_changed(GameManager.current_piece_color, GameManager.next_piece_color)
	_on_shots_until_ceiling_changed(GameManager.shots_until_ceiling)
	_on_drops_remaining_changed(maxi(GameManager.ADVANCES_TO_WIN - GameManager.ceiling_advances_survived, 0))
	_refresh_level_label()
	_refresh_active_modifiers()


func _refresh_level_label() -> void:
	level_label.text = "Level: %d   Set %d (Round %d/%d)" % [
		GameManager.current_level,
		GameManager.set_number_for_level(),
		GameManager.round_in_set_for_level(),
		GameManager.LEVEL_GROUP_SIZE,
	]


func _on_score_changed(new_score: int) -> void:
	score_label.text = "Score: %d" % new_score


## Once GameManager.ceiling_advances_survived reaches ADVANCES_TO_WIN, no
## further ceiling advance will happen this level (see
## GameManager.register_shot_fired()) -- the countdown shown here just
## ticks down to the level actually ending, so the label switches from
## "Next Drop" to "Final Shots" to stop implying another row is coming.
func _on_shots_until_ceiling_changed(_value: int) -> void:
	_refresh_next_drop_label()


func _on_drops_remaining_changed(value: int) -> void:
	drops_remaining_label.text = "Drops Left: %d" % value
	_refresh_next_drop_label()


func _refresh_next_drop_label() -> void:
	if GameManager.ceiling_advances_survived >= GameManager.ADVANCES_TO_WIN:
		next_drop_label.text = "Final Shots: %d" % GameManager.shots_until_ceiling
	else:
		next_drop_label.text = "Next Drop: %d" % GameManager.shots_until_ceiling


func _refresh_active_modifiers() -> void:
	var summaries := GameManager.get_active_modifier_summaries()
	if summaries.is_empty():
		active_modifiers_label.text = ""
	else:
		active_modifiers_label.text = "Active: " + ", ".join(summaries)


func _on_piece_queue_changed(_current: GameManager.PieceColor, next: GameManager.PieceColor) -> void:
	next_icon.texture = GameManager.get_piece_icon_texture(next)
	next_icon.modulate = GameManager.get_piece_icon_color(next)
	next_name_label.text = GameManager.PieceColor.keys()[next]


func _on_game_over() -> void:
	game_over_label.text = "GAME OVER"
	game_over_label.visible = true
	main_menu_button.visible = true


func _on_main_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn")


func _on_level_complete() -> void:
	level_complete_label.visible = true
	next_level_preview_label.text = _describe_next_level_preview()
	next_level_preview_label.visible = true
	card_choices.visible = true
	_offered_cards = GameManager.draw_level_up_cards()
	for i in range(card_buttons.size()):
		if i < _offered_cards.size():
			var card: Card = _offered_cards[i]
			card_buttons[i].text = "%s\n\n%s" % [card.title, card.description]
			card_buttons[i].visible = true
		else:
			card_buttons[i].visible = false


func _on_card_button_pressed(index: int) -> void:
	if index >= _offered_cards.size():
		return
	var picked: Card = _offered_cards[index]
	var offered := _offered_cards
	level_complete_label.visible = false
	next_level_preview_label.visible = false
	card_choices.visible = false
	_offered_cards = []
	GameManager.choose_level_up_card(picked, offered)


func _on_game_reset() -> void:
	game_over_label.visible = false
	main_menu_button.visible = false
	level_complete_label.visible = false
	next_level_preview_label.visible = false
	card_choices.visible = false
	_refresh_level_label()
	_refresh_active_modifiers()


## Summarizes how the next level's baseline starting_rows/shots_between_drops
## differ from the current level's, independent of which of the 3 offered
## cards the player ends up picking -- see GameManager.preview_next_level_deltas().
func _describe_next_level_preview() -> String:
	var deltas := GameManager.preview_next_level_deltas()
	var rows_delta: int = deltas.get("starting_rows", 0)
	var shots_delta: int = deltas.get("shots_between_drops", 0)
	var parts: Array[String] = []
	if rows_delta != 0:
		parts.append("Starting Rows %+d" % rows_delta)
	if shots_delta != 0:
		parts.append("Shots Between Drops %+d" % shots_delta)
	if parts.is_empty():
		return "Next level: no baseline changes"
	return "Next level: " + ", ".join(parts)
