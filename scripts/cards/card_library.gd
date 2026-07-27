class_name CardLibrary
extends RefCounted
## Pure loading utility -- scans res://resources/cards/ for Card resources.
## Holds no state itself; GameManager owns the run-scoped pick/cooldown
## tracking (see GameManager.draw_level_up_cards()/apply_card()).

const CARDS_DIR: String = "res://resources/cards/"


static func load_all_cards() -> Array[Card]:
	var cards: Array[Card] = []
	var dir := DirAccess.open(CARDS_DIR)
	if dir == null:
		push_warning("CardLibrary: could not open %s" % CARDS_DIR)
		return cards
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			var card := load(CARDS_DIR + file_name) as Card
			if card != null:
				cards.append(card)
		file_name = dir.get_next()
	dir.list_dir_end()
	return cards
