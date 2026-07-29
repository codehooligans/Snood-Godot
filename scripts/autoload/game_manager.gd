extends Node
## Global game state: the piece registry, score, piece queue, level
## progression, and cross-cutting signals Board/Launcher/UI hook into. Grid
## data, neighbor math, and firing/aiming stay in Board/Launcher, not here.

enum PieceColor {
	GEJI,
	JAKE,
	MIDORIBE,
	MILDRED,
	SPIKE,
	SUNNY,
	ZOD,
}

## One shared scene for every regular piece color -- see scenes/piece/Piece.tscn
## and PieceDefinition. Board.place_piece()/Launcher._load_piece() should go
## through create_piece() below rather than instantiating this directly, so
## the definition (texture/tint/color) always gets applied consistently.
const PIECE_SCENE: PackedScene = preload("res://scenes/piece/Piece.tscn")

## Loaded once at startup from resources/pieces/*.tres -- see
## PieceDefinitionLibrary. Keyed by the color each definition declares.
var _piece_definitions: Dictionary[PieceColor, PieceDefinition] = {}

## -- Level-progression baseline curve, see CLAUDE.md "Planned: level
## progression & card system" for the full design. Cards add deltas via
## active_modifiers on top of this baseline.
##
## Rows and shots-between-drops both move in LEVEL_GROUP_SIZE-level blocks
## (currently 3: levels 1-3, 4-6, 7-9, ...), not every single level -- see
## _group_index()/_position_in_group(). Kept as one named constant so
## changing the block size later (e.g. to 4 or 5) is a one-line change.
const LEVEL_GROUP_SIZE: int = 3
## starting_rows grows by 1 per group, capped after this many groups (so it
## maxes out at BASE_STARTING_ROWS + MAX_ROW_GROUPS = 6).
const MAX_ROW_GROUPS: int = 3
const BASE_STARTING_ROWS: int = 3
const MIN_STARTING_ROWS: int = 2
## Each new group's *starting* shots value is 1 less than the previous
## group's starting value (not 1 less than where it ended) -- see
## effective_shots_between_drops(). This is deliberate: resetting all the
## way back to BASE_SHOTS_BETWEEN_DROPS every group would be a predictable,
## gameable "free relief" every 3 levels forever.
const BASE_SHOTS_BETWEEN_DROPS: int = 10
const MIN_SHOTS_BETWEEN_DROPS: int = 4
const BASE_SAFE_ROW_COUNT: int = 10
## safe_row_count only moves via cards, capped at BASE_SAFE_ROW_COUNT + this.
const MAX_SAFE_ROW_COUNT_GROWTH: int = 2
const ADVANCES_TO_WIN: int = 4 # fixed target, does not scale with level

## -- Card system, see CLAUDE.md "Planned: level progression & card system".
const CARDS_PER_OFFER: int = 3
## A UNIQUE card offered but not picked goes on a randomized cooldown in
## this range (levels) before it can be offered again -- deliberately not a
## fixed number, so its reappearance isn't predictable.
const UNIQUE_COOLDOWN_MIN_LEVELS: int = 8
const UNIQUE_COOLDOWN_MAX_LEVELS: int = 15

signal score_changed(new_score: int)
signal piece_queue_changed(current: PieceColor, next: PieceColor)
signal group_popped(coords: Array[Vector2i])
signal pieces_fell(coords: Array[Vector2i])
signal game_over
signal game_reset
signal ceiling_advanced
signal level_complete
signal shots_until_ceiling_changed(value: int)
signal drops_remaining_changed(value: int)

var score: int = 0
var current_piece_color: PieceColor
var next_piece_color: PieceColor
var is_game_over: bool = false
var is_level_complete: bool = false
var current_level: int = 1
var ceiling_advances_survived: int = 0
var shots_until_ceiling: int = 0

## How many settled pieces of each color are currently on the board. Kept
## up to date by Board (place_piece/pop_group/drop_floating) so _random_color()
## can restrict the piece queue to colors that still have a match target --
## otherwise a freshly-introduced color with zero copies on the board could
## never be popped, since matching needs 2 more of that exact color nearby.
var color_counts: Dictionary[PieceColor, int] = {}

## Each entry: {title, shots_between_drops, starting_rows, safe_row_count,
## score_bonus_percent, remaining_levels}. remaining_levels == -1 means
## permanent for the rest of the run; ticked down in advance_level().
var active_modifiers: Array[Dictionary] = []

var _all_cards: Array[Card] = []
## UNIQUE cards, once picked, are removed from the pool for the rest of the
## run (tracked here by id).
var picked_unique_ids: Array[String] = []
## UNIQUE cards offered but not picked go on a cooldown: id -> the level
## number they become eligible again.
var unique_cooldown_until_level: Dictionary[String, int] = {}


func _ready() -> void:
	_all_cards = CardLibrary.load_all_cards()
	_piece_definitions = PieceDefinitionLibrary.load_all_definitions()
	current_piece_color = _random_color()
	next_piece_color = _random_color()
	_set_shots_until_ceiling(effective_shots_between_drops())


## Instantiates the one shared piece scene and applies the given color's
## PieceDefinition (texture/tint/identity) to it. Board and Launcher should
## always create pieces through this rather than instantiating PIECE_SCENE
## directly, so a piece is never left without its visual data applied.
func create_piece(color: PieceColor) -> Piece:
	var piece := PIECE_SCENE.instantiate() as Piece
	piece.apply_definition(get_piece_definition(color))
	return piece


func get_piece_definition(color: PieceColor) -> PieceDefinition:
	return _piece_definitions.get(color)


func get_piece_icon_texture(color: PieceColor) -> Texture2D:
	var definition := get_piece_definition(color)
	return definition.texture if definition != null else null


func get_piece_icon_color(color: PieceColor) -> Color:
	var definition := get_piece_definition(color)
	return definition.tint if definition != null else Color.WHITE


func advance_piece_queue() -> void:
	current_piece_color = next_piece_color
	next_piece_color = _random_color()
	piece_queue_changed.emit(current_piece_color, next_piece_color)


func add_score(popped_count: int) -> void:
	var base_points: int = popped_count * 10
	var multiplier: float = 1.0 + (_modifier_total("score_bonus_percent") / 100.0)
	score += int(round(base_points * multiplier))
	score_changed.emit(score)


func trigger_game_over() -> void:
	if is_game_over or is_level_complete:
		return
	is_game_over = true
	game_over.emit()


func trigger_level_complete() -> void:
	if is_game_over or is_level_complete:
		return
	is_level_complete = true
	level_complete.emit()


## Called by the launcher each time a piece is fired. Every
## effective_shots_between_drops() shots, the ceiling drops a row -- unless
## the survive-N-advances win condition has already been met (see
## register_ceiling_survived() below), in which case this shot-cycle is the
## "final stretch": no further row gets inserted, and reaching zero here
## ends the level outright instead of triggering another advance.
func register_shot_fired() -> void:
	_set_shots_until_ceiling(shots_until_ceiling - 1)
	if shots_until_ceiling <= 0:
		if ceiling_advances_survived >= ADVANCES_TO_WIN:
			trigger_level_complete()
		else:
			_set_shots_until_ceiling(effective_shots_between_drops())
			ceiling_advanced.emit()


func _set_shots_until_ceiling(value: int) -> void:
	shots_until_ceiling = value
	shots_until_ceiling_changed.emit(value)


## Called by Board after a ceiling advance resolves without ending the game.
## Deliberately does NOT end the level the instant ADVANCES_TO_WIN is reached
## -- that would mean the row Board just inserted and filled appears only to
## have the level end before the player ever gets a shot at it. Instead this
## just records the survival (so `Drops Left` reads 0); register_shot_fired()
## is what actually ends the level, once the player finishes out one more
## full shots_between_drops cycle against this final board.
func register_ceiling_survived() -> void:
	_set_ceiling_advances_survived(ceiling_advances_survived + 1)


func _set_ceiling_advances_survived(value: int) -> void:
	ceiling_advances_survived = value
	drops_remaining_changed.emit(maxi(ADVANCES_TO_WIN - value, 0))


## Full run reset (new game from the main menu / after game-over).
func reset_game() -> void:
	score = 0
	current_level = 1
	active_modifiers.clear()
	picked_unique_ids.clear()
	unique_cooldown_until_level.clear()
	is_game_over = false
	is_level_complete = false
	_set_ceiling_advances_survived(0)
	color_counts.clear()
	_set_shots_until_ceiling(effective_shots_between_drops())
	current_piece_color = _random_color()
	next_piece_color = _random_color()
	score_changed.emit(score)
	piece_queue_changed.emit(current_piece_color, next_piece_color)
	game_reset.emit()


## 3 cards drawn via weighted random (without replacement) from every
## active, currently-eligible card -- eligible meaning: current_level has
## reached the card's min_level gate, it's not a UNIQUE card already picked
## this run, and not a UNIQUE card still on its decline cooldown. See
## Card.get_rarity_weight() for how the weighting works.
func draw_level_up_cards() -> Array[Card]:
	var eligible: Array[Card] = []
	for card: Card in _all_cards:
		if not card.active:
			continue
		if current_level < card.min_level:
			continue
		if card.id in picked_unique_ids:
			continue
		if unique_cooldown_until_level.get(card.id, 0) > current_level:
			continue
		eligible.append(card)
	return _weighted_draw_without_replacement(eligible, CARDS_PER_OFFER)


func _weighted_draw_without_replacement(pool: Array[Card], count: int) -> Array[Card]:
	var remaining := pool.duplicate()
	var drawn: Array[Card] = []
	while not remaining.is_empty() and drawn.size() < count:
		var total_weight: float = 0.0
		for card: Card in remaining:
			total_weight += 1.0 / card.get_rarity_weight()
		var roll: float = randf() * total_weight
		var cumulative: float = 0.0
		for i in range(remaining.size()):
			var card: Card = remaining[i]
			cumulative += 1.0 / card.get_rarity_weight()
			if roll <= cumulative:
				drawn.append(card)
				remaining.remove_at(i)
				break
	return drawn


## Called by the level-complete card picker once the player clicks one of
## the offered cards. Puts any declined UNIQUE cards on cooldown, then
## advances to the next level, applying the pick as part of that transition
## (see advance_level() for why the ordering there matters).
func choose_level_up_card(picked: Card, offered: Array[Card]) -> void:
	for card: Card in offered:
		if card == picked:
			continue
		if card.rarity == Card.Rarity.UNIQUE:
			var cooldown := randi_range(UNIQUE_COOLDOWN_MIN_LEVELS, UNIQUE_COOLDOWN_MAX_LEVELS)
			unique_cooldown_until_level[card.id] = current_level + cooldown
	advance_level(picked)


func _apply_card(card: Card) -> void:
	if card.effect_type == Card.EffectType.STAT_DELTA:
		var remaining_levels: int = card.duration_levels
		if remaining_levels == Card.DURATION_UNTIL_GROUP_END:
			# Resolved into a concrete countdown right now, based on where in
			# the current group this was picked -- from here on it ticks down
			# exactly like any other duration-limited modifier.
			remaining_levels = LEVEL_GROUP_SIZE - _position_in_group(current_level)
		active_modifiers.append({
			"title": card.title,
			"shots_between_drops": card.shots_between_drops_delta,
			"starting_rows": card.starting_rows_delta,
			"safe_row_count": card.safe_row_count_delta,
			"score_bonus_percent": card.score_bonus_percent,
			"remaining_levels": remaining_levels,
		})
	# EffectType.TRIGGERED_ABILITY handling is Phase 2 -- see CLAUDE.md.
	if card.rarity == Card.Rarity.UNIQUE:
		picked_unique_ids.append(card.id)


## Human-readable summary of every currently-active card, for the HUD's
## "what's in play this run" display. Duration-limited modifiers show how
## many levels they have left; permanent ones (including single-pick UNIQUE
## cards) show plainly. Identical entries (the same card picked more than
## once -- common for permanent stat-delta cards) collapse into one line
## with a "(N)" count instead of repeating, so the list doesn't balloon
## over a long run.
func get_active_modifier_summaries() -> Array[String]:
	var counts: Dictionary[String, int] = {}
	var order: Array[String] = []
	for modifier: Dictionary in active_modifiers:
		var title: String = modifier.get("title", "")
		var remaining: int = modifier.get("remaining_levels", -1)
		var base: String
		if remaining < 0:
			base = title
		else:
			var level_word := "level" if remaining == 1 else "levels"
			base = "%s (%d %s left)" % [title, remaining, level_word]
		if not counts.has(base):
			order.append(base)
		counts[base] = counts.get(base, 0) + 1
	var summaries: Array[String] = []
	for base: String in order:
		var count: int = counts[base]
		if count > 1:
			summaries.append("%s (%d)" % [base, count])
		else:
			summaries.append(base)
	return summaries


## Moves to the next level after level-complete has been resolved. Score
## carries over; only per-level board state resets.
##
## Existing modifiers are ticked down BEFORE `new_card` (if any) is applied
## -- this ordering matters: if the new card were applied first and then
## ticked in this same call, a "1 level" duration card would immediately
## read remaining_levels == 1 and get dropped by _tick_modifier_durations()
## before the level it was picked for even started, making it a no-op. By
## ticking the old modifiers first and only adding the new one afterward,
## a freshly-picked card stays fully "fresh" through the level it's meant
## for and only gets ticked (and possibly expired) at the *next* transition.
## Also means DURATION_UNTIL_GROUP_END resolves against the level this card
## is about to start affecting (current_level, already incremented by the
## time _apply_card() runs), not the level that just ended.
func advance_level(new_card: Card = null) -> void:
	_tick_modifier_durations()
	current_level += 1
	is_level_complete = false
	_set_ceiling_advances_survived(0)
	color_counts.clear()
	if new_card:
		_apply_card(new_card)
	_set_shots_until_ceiling(effective_shots_between_drops())
	game_reset.emit()


func _tick_modifier_durations() -> void:
	var still_active: Array[Dictionary] = []
	for modifier: Dictionary in active_modifiers:
		var remaining: int = modifier.get("remaining_levels", -1)
		if remaining < 0:
			still_active.append(modifier)
		elif remaining > 1:
			modifier["remaining_levels"] = remaining - 1
			still_active.append(modifier)
		# else remaining == 1 -> expires now, dropped.
	active_modifiers = still_active


func register_piece_color(color: PieceColor) -> void:
	color_counts[color] = color_counts.get(color, 0) + 1


func unregister_piece_color(color: PieceColor) -> void:
	var remaining: int = color_counts.get(color, 0) - 1
	if remaining <= 0:
		color_counts.erase(color)
	else:
		color_counts[color] = remaining


## 0-indexed: how many complete LEVEL_GROUP_SIZE-level blocks have passed
## before this level. Levels 1..LEVEL_GROUP_SIZE are group 0, the next
## block is group 1, etc.
func _group_index(level: int) -> int:
	@warning_ignore("integer_division")
	return (level - 1) / LEVEL_GROUP_SIZE


## 0-indexed position of this level within its group (0 = first level of
## the group).
func _position_in_group(level: int) -> int:
	return (level - 1) % LEVEL_GROUP_SIZE


func effective_safe_row_count() -> int:
	var value: int = BASE_SAFE_ROW_COUNT + int(_modifier_total("safe_row_count"))
	return clampi(value, BASE_SAFE_ROW_COUNT, BASE_SAFE_ROW_COUNT + MAX_SAFE_ROW_COUNT_GROWTH)


## `level < 0` means "current_level" (the common case). `post_tick` sums
## modifiers as they'll look right after _tick_modifier_durations() runs
## (i.e. excludes ones expiring at the very next level transition) -- used
## by preview_next_level_deltas() below to preview the *next* level's value
## before any new card has been picked.
func effective_starting_rows(level: int = -1, post_tick: bool = false) -> int:
	var lvl: int = current_level if level < 0 else level
	var group: int = mini(_group_index(lvl), MAX_ROW_GROUPS)
	var baseline: int = BASE_STARTING_ROWS + group
	var modifier_total: float = _modifier_total_post_tick("starting_rows") if post_tick else _modifier_total("starting_rows")
	var value: int = baseline + int(modifier_total)
	var max_rows: int = BASE_STARTING_ROWS + MAX_ROW_GROUPS
	return clampi(value, MIN_STARTING_ROWS, max_rows)


## Each group's starting value is BASE_SHOTS_BETWEEN_DROPS minus the group
## index (10, 9, 8, 7, ...), then decreases by 1 per level within that
## group -- so group 0 is 10/9/8, group 1 is 9/8/7, group 2 is 8/7/6, etc.
## See effective_starting_rows() above for what `level`/`post_tick` mean.
func effective_shots_between_drops(level: int = -1, post_tick: bool = false) -> int:
	var lvl: int = current_level if level < 0 else level
	var group: int = _group_index(lvl)
	var group_start: int = BASE_SHOTS_BETWEEN_DROPS - group
	var baseline: int = group_start - _position_in_group(lvl)
	var modifier_total: float = _modifier_total_post_tick("shots_between_drops") if post_tick else _modifier_total("shots_between_drops")
	var value: int = baseline + int(modifier_total)
	return maxi(value, MIN_SHOTS_BETWEEN_DROPS)


func _modifier_total(key: String) -> float:
	var total: float = 0.0
	for modifier: Dictionary in active_modifiers:
		total += float(modifier.get(key, 0))
	return total


## Same as _modifier_total(), but skips modifiers with exactly 1 level
## remaining -- mirrors what _tick_modifier_durations() will drop when the
## next level actually starts, without mutating active_modifiers early.
func _modifier_total_post_tick(key: String) -> float:
	var total: float = 0.0
	for modifier: Dictionary in active_modifiers:
		if int(modifier.get("remaining_levels", -1)) == 1:
			continue
		total += float(modifier.get(key, 0))
	return total


## 1-indexed "Set" number for a level (current_level if omitted) -- a pure
## display concept layered on top of the 0-indexed _group_index() the actual
## curve math uses.
func set_number_for_level(level: int = -1) -> int:
	return _group_index(current_level if level < 0 else level) + 1


## 1-indexed position of a level within its LEVEL_GROUP_SIZE-level set
## (1..LEVEL_GROUP_SIZE).
func round_in_set_for_level(level: int = -1) -> int:
	return _position_in_group(current_level if level < 0 else level) + 1


## Preview of the very next level's baseline starting_rows/shots_between_drops
## relative to the current level's, computed BEFORE any new card is picked --
## shown above the level-complete card choices so the player can see what's
## changing regardless of which card they end up choosing. Deliberately does
## not simulate a not-yet-picked card's effect, only the natural curve plus
## whichever currently-active modifiers survive the level transition.
func preview_next_level_deltas() -> Dictionary:
	var next_level: int = current_level + 1
	return {
		"starting_rows": effective_starting_rows(next_level, true) - effective_starting_rows(),
		"shots_between_drops": effective_shots_between_drops(next_level, true) - effective_shots_between_drops(),
	}


## Restricted to colors still present on the board where possible, so a
## freshly-fired piece is never a color with zero existing match targets.
## Falls back to any color when the board has none yet (startup, or a
## freshly reset/empty board).
func _random_color() -> PieceColor:
	var available := color_counts.keys()
	if available.is_empty():
		return PieceColor.values().pick_random()
	return available.pick_random()
