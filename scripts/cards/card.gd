extends Resource
class_name Card
## A single level-up perk, authored as a .tres file in res://resources/cards/
## -- fully editable in the Inspector, no code changes needed for a plain
## stat-delta card. See CLAUDE.md "Planned: level progression & card system"
## for the full design this implements.

enum Rarity { COMMON, RARE, UNIQUE }
enum EffectType { STAT_DELTA, TRIGGERED_ABILITY }

## remaining_levels sentinels used by GameManager.active_modifiers (not this
## script's own duration_levels export, though duration_levels uses the same
## values -- see below).
const DURATION_PERMANENT: int = -1
## Expires at the end of the CURRENT 3-level group (GameManager.LEVEL_GROUP_SIZE),
## not a fixed level count -- resolved into an actual countdown at pick time
## in GameManager._apply_card(), based on where in the group it was picked.
const DURATION_UNTIL_GROUP_END: int = -2

## Weight (used as 1/weight in the draw probability) is derived from rarity,
## not separately authored -- previously this was a second manual field that
## could silently drift out of sync with the rarity dropdown. Higher rarity
## tier = rarer, same inverted convention as before: probability ∝ 1/weight,
## so COMMON is 5x as likely to be offered as RARE, and 10x as likely as
## UNIQUE. See get_rarity_weight().
const RARITY_WEIGHTS: Dictionary[Rarity, float] = {
	Rarity.COMMON: 1.0,
	Rarity.RARE: 5.0,
	Rarity.UNIQUE: 10.0,
}

@export var id: String = ""
@export var title: String = ""
@export_multiline var description: String = ""
## Toggle a card in/out of the eligible pool without deleting the file.
@export var active: bool = true

@export var rarity: Rarity = Rarity.COMMON

## Card won't be offered at all before this level -- a hard eligibility
## gate, not just a low draw weight (a huge weight only makes something
## statistically rare, it never guarantees zero appearances before some
## point). Default 1 = always eligible. See GameManager.draw_level_up_cards().
@export var min_level: int = 1

## -1 (DURATION_PERMANENT) = permanent for the rest of the run.
## -2 (DURATION_UNTIL_GROUP_END) = expires at the next level-group boundary.
## N >= 0 = expires after N levels.
@export var duration_levels: int = -1

@export var effect_type: EffectType = EffectType.STAT_DELTA

@export_group("Stat Delta Effects")
@export var shots_between_drops_delta: int = 0
@export var starting_rows_delta: int = 0
@export var safe_row_count_delta: int = 0
@export var score_bonus_percent: float = 0.0

@export_group("Triggered Ability")
## Only used when effect_type == TRIGGERED_ABILITY. Matched against a small,
## hand-coded set of known ability IDs -- Phase 2, not yet implemented, see
## CLAUDE.md. Cards using this should stay `active = false` until then.
@export var ability_id: String = ""


func get_rarity_weight() -> float:
	return RARITY_WEIGHTS.get(rarity, 1.0)
