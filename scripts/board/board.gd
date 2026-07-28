extends Node2D
class_name Board
## Owns the hex-offset grid of settled pieces: coordinate math, neighbor
## lookups, and matching/connectivity/gravity logic. The Launcher calls
## place_piece() + resolve_attachment() once a fired piece lands.
## Grid coords are (col, row) with row 0 at the ceiling. Odd rows are
## shifted right by half a tile to produce the classic hex-offset layout.

const TILE_SIZE: float = 64.0
const ROW_HEIGHT: float = TILE_SIZE # rows abut with no vertical overlap

## Every row is COLS_PER_ROW wide now, whichever parity it is -- only the
## half-tile x_offset (see grid_to_local()) alternates. This matches the
## reference Snood layout: one row flush-left with a half-tile gap on the
## right, the next row shifted a half-tile right so it's flush on the right
## instead. Previously even/odd rows had different widths (12 vs 11), which
## is also what made the ceiling-advance parity-flip issue possible; a
## uniform column count can't have that problem, since a piece's column is
## always in-range no matter which parity its row ends up being.
const COLS_PER_ROW: int = 11

## Native pixel size of the placeholder icon.svg texture every piece scene
## currently uses -- pieces are scaled down from this to fit TILE_SIZE.
const NATIVE_PIECE_SIZE: float = 128.0

const NEIGHBOR_OFFSETS_EVEN: Array[Vector2i] = [
	Vector2i(-1, 0), Vector2i(1, 0),
	Vector2i(-1, -1), Vector2i(0, -1),
	Vector2i(-1, 1), Vector2i(0, 1),
]
const NEIGHBOR_OFFSETS_ODD: Array[Vector2i] = [
	Vector2i(-1, 0), Vector2i(1, 0),
	Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(0, 1), Vector2i(1, 1),
]

const MIN_MATCH_SIZE: int = 3
## COLS_PER_ROW tiles plus the one half-tile gap that every row has on
## whichever side it isn't flush against.
const BOARD_WIDTH: float = COLS_PER_ROW * TILE_SIZE + TILE_SIZE * 0.5

@onready var pieces_container: Node2D = $Pieces
@onready var danger_zone: ColorRect = $DangerZone

var grid: Dictionary[Vector2i, Piece] = {}

## Number of times advance_ceiling() has fired. Existing pieces keep their
## original (col, row) forever -- see advance_ceiling() -- so this offset,
## not the stored row, is what actually represents "distance from the
## ceiling" for rendering, parity, and neighbor purposes.
var ceiling_offset: int = 0


func _ready() -> void:
	_fill_starting_rows(GameManager.effective_starting_rows())
	_update_danger_zone()
	GameManager.ceiling_advanced.connect(advance_ceiling)
	GameManager.game_reset.connect(_on_game_reset)


## Repositions the DangerZone band to match GameManager.effective_safe_row_count(),
## which can change between levels (cards can push it up to +2 over
## baseline). Only needs to run when that value could have changed --
## _ready() and level transitions -- since it doesn't depend on
## ceiling_offset at all (the ceiling's on-screen position is fixed; see
## grid_to_local()).
func _update_danger_zone() -> void:
	var top: float = GameManager.effective_safe_row_count() * ROW_HEIGHT
	danger_zone.offset_top = top
	danger_zone.offset_bottom = top + TILE_SIZE


## A stored row's actual on-screen row, accounting for how many rows have
## been inserted above it since it was placed.
func _effective_row(row: int) -> int:
	return row + ceiling_offset


## Every row has the same column count now -- see COLS_PER_ROW. Kept as a
## function (rather than inlining the constant at call sites) since it used
## to vary by parity and callers still read naturally either way.
func cols_in_row(_row: int) -> int:
	return COLS_PER_ROW


## Local-space pixel center of a grid cell, relative to the Board node.
## X (and therefore column validity) depends only on the row's own fixed
## parity; only Y depends on ceiling_offset, so existing pieces slide
## straight down as the ceiling advances instead of shifting sideways.
func grid_to_local(coord: Vector2i) -> Vector2:
	var x_offset := TILE_SIZE * 0.5 if posmod(coord.y, 2) == 1 else 0.0
	var x := coord.x * TILE_SIZE + TILE_SIZE * 0.5 + x_offset
	var y := _effective_row(coord.y) * ROW_HEIGHT + TILE_SIZE * 0.5
	return Vector2(x, y)


func get_neighbors(coord: Vector2i) -> Array[Vector2i]:
	var offsets := NEIGHBOR_OFFSETS_EVEN if posmod(coord.y, 2) == 0 else NEIGHBOR_OFFSETS_ODD
	var result: Array[Vector2i] = []
	for offset in offsets:
		var neighbor := coord + offset
		if _effective_row(neighbor.y) >= 0 and neighbor.x >= 0 and neighbor.x < cols_in_row(neighbor.y):
			result.append(neighbor)
	return result


func place_piece(coord: Vector2i, piece_color: GameManager.PieceColor) -> Piece:
	var piece := GameManager.create_piece(piece_color)
	piece.grid_coord = coord
	piece.position = grid_to_local(coord)
	piece.scale = Vector2.ONE * (TILE_SIZE / NATIVE_PIECE_SIZE)
	pieces_container.add_child(piece)
	grid[coord] = piece
	GameManager.register_piece_color(piece_color)
	return piece


## Same-color connected group reachable from start via get_neighbors(),
## found by flood fill. Always includes start itself.
func get_connected_group(start: Vector2i) -> Array[Vector2i]:
	if not grid.has(start):
		return []
	var target_color: GameManager.PieceColor = grid[start].piece_color
	var visited: Dictionary[Vector2i, bool] = {}
	var stack: Array[Vector2i] = [start]
	var group: Array[Vector2i] = []
	while not stack.is_empty():
		var coord: Vector2i = stack.pop_back()
		if visited.has(coord):
			continue
		visited[coord] = true
		group.append(coord)
		for neighbor in get_neighbors(coord):
			if not visited.has(neighbor) and grid.has(neighbor) \
					and grid[neighbor].piece_color == target_color:
				stack.append(neighbor)
	return group


## Grid coords not connected, directly or transitively, to the ceiling
## (effective row 0 -- the newest row is always effective row 0, see
## advance_ceiling()).
func get_floating_coords() -> Array[Vector2i]:
	var anchored: Dictionary[Vector2i, bool] = {}
	var stack: Array[Vector2i] = []
	for coord in grid.keys():
		if _effective_row(coord.y) == 0:
			stack.append(coord)
	while not stack.is_empty():
		var coord: Vector2i = stack.pop_back()
		if anchored.has(coord):
			continue
		anchored[coord] = true
		for neighbor in get_neighbors(coord):
			if not anchored.has(neighbor) and grid.has(neighbor):
				stack.append(neighbor)
	var floating: Array[Vector2i] = []
	for coord in grid.keys():
		if not anchored.has(coord):
			floating.append(coord)
	return floating


func pop_group(coords: Array[Vector2i]) -> void:
	for coord in coords:
		GameManager.unregister_piece_color(grid[coord].piece_color)
		grid[coord].pop()
		grid.erase(coord)
	GameManager.add_score(coords.size())
	GameManager.group_popped.emit(coords)


func drop_floating() -> void:
	var floating := get_floating_coords()
	if floating.is_empty():
		return
	for coord in floating:
		GameManager.unregister_piece_color(grid[coord].piece_color)
		grid[coord].fall()
		grid.erase(coord)
	GameManager.pieces_fell.emit(floating)


## Nearest grid coord to a Board-local position, clamped onto the grid.
func local_to_grid(local_pos: Vector2) -> Vector2i:
	var effective_row := int(round((local_pos.y - TILE_SIZE * 0.5) / ROW_HEIGHT))
	effective_row = max(effective_row, 0)
	var row := effective_row - ceiling_offset
	var x_offset := TILE_SIZE * 0.5 if posmod(row, 2) == 1 else 0.0
	var col := int(round((local_pos.x - TILE_SIZE * 0.5 - x_offset) / TILE_SIZE))
	col = clamp(col, 0, cols_in_row(row) - 1)
	return Vector2i(col, row)


## True if a settled piece's center is within one tile of a Board-local
## position -- used by the launcher to detect when a flying piece has hit
## the settled stack.
func has_collision_near(local_pos: Vector2) -> bool:
	for piece: Piece in grid.values():
		if piece.position.distance_to(local_pos) < TILE_SIZE * 0.9:
			return true
	return false


## Nearest empty cell to a Board-local position: the direct grid cell if
## free, otherwise the closest unoccupied neighbor found by expanding
## outward. Used by the launcher to snap a landed piece onto the grid.
func find_empty_cell_near(local_pos: Vector2) -> Vector2i:
	var start := local_to_grid(local_pos)
	if not grid.has(start):
		return start
	var visited: Dictionary[Vector2i, bool] = {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var coord: Vector2i = queue.pop_front()
		for neighbor in get_neighbors(coord):
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			if not grid.has(neighbor):
				return neighbor
			queue.append(neighbor)
	return start # Grid is full; caller should treat this as game-over territory.


## Called once a piece has settled at coord (attached by the launcher, or by
## any other means). Pops its color group if it meets MIN_MATCH_SIZE, then
## drops anything left floating as a result. An empty board after that is
## an instant level win, regardless of how many ceiling advances have
## happened yet.
func resolve_attachment(coord: Vector2i) -> void:
	var group := get_connected_group(coord)
	if group.size() >= MIN_MATCH_SIZE:
		pop_group(group)
		drop_floating()
	_check_game_over()
	if not GameManager.is_game_over and grid.is_empty():
		GameManager.trigger_level_complete()


## A piece surviving at or past GameManager.effective_safe_row_count() after
## matching/gravity have resolved means the stack has reached the danger line.
func _check_game_over() -> void:
	var safe_row_count := GameManager.effective_safe_row_count()
	for coord in grid.keys():
		if _effective_row(coord.y) >= safe_row_count:
			GameManager.trigger_game_over()
			return


## How long the existing stack takes to visually slide down one row when the
## ceiling advances. Purely cosmetic -- game logic (game-over/win checks,
## grid state) is already final the instant this function returns; nothing
## waits on this tween, so it can't affect timing/fairness, only feel.
const CEILING_SHIFT_DURATION: float = 0.18

## Raises the danger line by inserting a fresh row at the top. Existing
## pieces keep their original (col, row) key -- and their original column
## alignment, see grid_to_local() -- forever; only their effective row (and
## therefore their Y position) changes, so they slide straight down with no
## sideways shift and nothing is ever squeezed out or overlapped.
func advance_ceiling() -> void:
	ceiling_offset += 1
	var shift_tween := create_tween()
	shift_tween.set_parallel(true)
	shift_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for coord: Vector2i in grid.keys():
		shift_tween.tween_property(grid[coord], "position", grid_to_local(coord), CEILING_SHIFT_DURATION)
	_fill_row(-ceiling_offset)
	_check_game_over()
	if not GameManager.is_game_over:
		GameManager.register_ceiling_survived()


func _on_game_reset() -> void:
	for piece: Piece in grid.values():
		piece.queue_free()
	grid.clear()
	ceiling_offset = 0
	_fill_starting_rows(GameManager.effective_starting_rows())
	_update_danger_zone()


func _fill_row(row: int) -> void:
	var colors := GameManager.PieceColor.values()
	for col in range(cols_in_row(row)):
		place_piece(Vector2i(col, row), colors[randi() % colors.size()])


## Random-noise fill for the first row_count rows at the start of a level.
## Not curated level layouts -- see CLAUDE.md for that as a future item.
func _fill_starting_rows(row_count: int) -> void:
	for row in range(row_count):
		_fill_row(row)
