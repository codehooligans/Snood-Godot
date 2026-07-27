extends Resource
class_name PieceDefinition
## Visual data for one of the 7 regular piece colors, authored as a .tres
## file in res://resources/pieces/ -- fully editable in the Inspector, no
## code changes needed to swap art per color (e.g. when icon.svg is
## replaced with real per-character art). Piece identity itself stays the
## GameManager.PieceColor enum, not this resource -- see CLAUDE.md
## "Planned: special Snood pieces" for why that distinction matters.

@export var piece_color: GameManager.PieceColor
@export var display_name: String = ""
@export var texture: Texture2D
@export var tint: Color = Color.WHITE
