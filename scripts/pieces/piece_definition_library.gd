class_name PieceDefinitionLibrary
extends RefCounted
## Pure loading utility -- scans res://resources/pieces/ for PieceDefinition
## resources, keyed by the color each one declares. Holds no state itself;
## GameManager caches the result. Mirrors CardLibrary's approach.

const PIECES_DIR: String = "res://resources/pieces/"


static func load_all_definitions() -> Dictionary[GameManager.PieceColor, PieceDefinition]:
	var definitions: Dictionary[GameManager.PieceColor, PieceDefinition] = {}
	var dir := DirAccess.open(PIECES_DIR)
	if dir == null:
		push_warning("PieceDefinitionLibrary: could not open %s" % PIECES_DIR)
		return definitions
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			var definition := load(PIECES_DIR + file_name) as PieceDefinition
			if definition != null:
				definitions[definition.piece_color] = definition
		file_name = dir.get_next()
	dir.list_dir_end()
	return definitions
