extends Node2D
class_name Launcher
## Aims and fires the current piece at the Board. The flying piece moves
## under direct control (not physics), bounces off the side walls, and
## snaps into the nearest empty grid cell on hitting the ceiling or a
## settled piece. Needs a direct Board reference for grid queries; talks
## to GameManager only for piece-queue state.

const SPEED: float = 900.0
const AIM_MIN_RADIANS: float = -170.0 * (PI / 180.0)
const AIM_MAX_RADIANS: float = -10.0 * (PI / 180.0)
## Generous on purpose -- a shallow-angle shot that bounces off a wall can
## easily rack up more than the board's own width+height before it reaches
## the ceiling or a piece, and a preview that runs out of budget mid-air
## (in open space, nothing actually blocking it) reads as a bug, not a
## design choice. This comfortably covers worst-case angle + MAX_AIM_BOUNCES.
const AIM_PREVIEW_LENGTH: float = 3000.0
const MAX_AIM_BOUNCES: int = 4
const AIM_SAMPLE_STEP: float = 8.0

@onready var board: Board = get_node("../Board")
@onready var aim_line: Line2D = $AimLine

var _flying_piece: Piece
var _velocity: Vector2
var _aim_direction: Vector2 = Vector2.UP


func _ready() -> void:
	_load_piece(GameManager.current_piece_color)
	_update_aim_line()
	GameManager.game_reset.connect(_on_game_reset)


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_game_over or GameManager.is_level_complete:
		return
	if event is InputEventMouseMotion:
		_update_aim(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_fire()


func _physics_process(delta: float) -> void:
	if GameManager.is_game_over or GameManager.is_level_complete \
			or _flying_piece == null or _flying_piece.state != Piece.State.FLYING:
		return
	_flying_piece.position += _velocity * delta
	_handle_wall_bounce()
	if _check_landing():
		_attach_flying_piece()


func _update_aim(mouse_global_pos: Vector2) -> void:
	var direction := (mouse_global_pos - global_position).normalized()
	var angle: float = clamp(direction.angle(), AIM_MIN_RADIANS, AIM_MAX_RADIANS)
	_aim_direction = Vector2.from_angle(angle)
	_update_aim_line()


## Traces the same wall-bounce path _handle_wall_bounce() would apply to a
## fired piece, so the preview line bends at the wall instead of just
## stopping there -- and, like the real projectile, stops short the moment
## it would touch a settled piece (see has_collision_near() below).
func _update_aim_line() -> void:
	var half: float = Board.TILE_SIZE * 0.5
	var left: float = half
	var right: float = Board.BOARD_WIDTH - half
	var board_pos: Vector2 = board.to_local(global_position)
	var direction := _aim_direction
	var remaining: float = AIM_PREVIEW_LENGTH
	var points := PackedVector2Array([Vector2.ZERO])
	var blocked := false
	for _bounce in range(MAX_AIM_BOUNCES + 1):
		var dist_to_wall: float = INF
		if direction.x < 0.0:
			dist_to_wall = (board_pos.x - left) / -direction.x
		elif direction.x > 0.0:
			dist_to_wall = (right - board_pos.x) / direction.x
		var dist_to_ceiling: float = INF
		if direction.y < 0.0:
			dist_to_ceiling = (board_pos.y - half) / -direction.y
		var segment_length: float = min(remaining, dist_to_wall, dist_to_ceiling)
		var dist_to_piece: float = _find_collision_in_segment(board_pos, direction, segment_length)
		var step: float = segment_length
		if dist_to_piece >= 0.0:
			step = dist_to_piece
			blocked = true
		board_pos += direction * step
		points.append(to_local(board.to_global(board_pos)))
		remaining -= step
		if blocked or remaining <= 0.0 or step >= dist_to_ceiling:
			break
		direction.x = -direction.x
	aim_line.points = points


## Board-local distance along direction, from start, to the first sample
## point that would collide with a settled piece -- or -1.0 if the whole
## segment is clear.
func _find_collision_in_segment(start: Vector2, direction: Vector2, length: float) -> float:
	var traveled: float = AIM_SAMPLE_STEP
	while traveled < length:
		if board.has_collision_near(start + direction * traveled):
			return traveled
		traveled += AIM_SAMPLE_STEP
	return -1.0


func _fire() -> void:
	if _flying_piece == null or _flying_piece.state == Piece.State.FLYING:
		return
	_flying_piece.state = Piece.State.FLYING
	_velocity = _aim_direction * SPEED


func _handle_wall_bounce() -> void:
	var local_pos: Vector2 = board.to_local(_flying_piece.global_position)
	var half: float = Board.TILE_SIZE * 0.5
	if local_pos.x <= half and _velocity.x < 0.0:
		_velocity.x = -_velocity.x
	elif local_pos.x >= Board.BOARD_WIDTH - half and _velocity.x > 0.0:
		_velocity.x = -_velocity.x


func _check_landing() -> bool:
	var local_pos: Vector2 = board.to_local(_flying_piece.global_position)
	return local_pos.y <= board.TILE_SIZE * 0.5 or board.has_collision_near(local_pos)


func _attach_flying_piece() -> void:
	var local_pos: Vector2 = board.to_local(_flying_piece.global_position)
	var coord := board.find_empty_cell_near(local_pos)
	var piece_color: GameManager.PieceColor = _flying_piece.piece_color
	_flying_piece.queue_free()
	_flying_piece = null
	board.place_piece(coord, piece_color)
	board.resolve_attachment(coord)
	if GameManager.is_game_over or GameManager.is_level_complete:
		return
	# Only counted -- and only able to trigger a ceiling advance -- once this
	# shot has fully landed and settled, never while a piece is still flying.
	GameManager.register_shot_fired()
	GameManager.advance_piece_queue()
	_load_piece(GameManager.current_piece_color)


func _load_piece(piece_color: GameManager.PieceColor) -> void:
	var piece := GameManager.create_piece(piece_color)
	piece.position = Vector2.ZERO
	piece.scale = Vector2.ONE * (Board.TILE_SIZE / Board.NATIVE_PIECE_SIZE)
	add_child(piece)
	_flying_piece = piece


func _on_game_reset() -> void:
	if _flying_piece != null:
		_flying_piece.queue_free()
		_flying_piece = null
	_velocity = Vector2.ZERO
	_load_piece(GameManager.current_piece_color)
	_update_aim_line()
