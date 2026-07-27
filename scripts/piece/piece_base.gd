extends Area2D
class_name Piece
## Shared behavior for every piece color -- all 7 regular colors instance
## this same scenes/piece/Piece.tscn now (see GameManager.create_piece()),
## rather than each having their own near-duplicate scene. Holds identity +
## visuals only; grid placement and matching logic live in Board.

enum State {
	IDLE,
	FLYING,
	POPPING,
	FALLING,
}

## Not @export -- there's one shared scene now, so this is always set at
## instantiation time via apply_definition(), never authored per-scene.
var piece_color: GameManager.PieceColor

var state: State = State.IDLE
var grid_coord: Vector2i


## Applies a PieceDefinition's visual data. Called once, right after
## instantiation, by GameManager.create_piece().
func apply_definition(definition: PieceDefinition) -> void:
	piece_color = definition.piece_color
	$Sprite2D.texture = definition.texture
	$Sprite2D.modulate = definition.tint


func pop() -> void:
	if state == State.POPPING:
		return
	state = State.POPPING
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "scale", Vector2.ZERO, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property($Sprite2D, "modulate:a", 0.0, 0.25)
	tween.chain().tween_callback(queue_free)


func fall() -> void:
	if state == State.FALLING:
		return
	state = State.FALLING
	collision_layer = 0
	collision_mask = 0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "position:y", position.y + 800.0, 0.6) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(self, "rotation", rotation + randf_range(-3.0, 3.0), 0.6)
	tween.chain().tween_callback(queue_free)
