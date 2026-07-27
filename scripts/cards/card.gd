extends Resource
class_name Card
## A single level-up perk, authored as a .tres file in res://resources/cards/
## -- fully editable in the Inspector, no code changes needed for a plain
## stat-delta card. See CLAUDE.md "Planned: level progression & card system"
## for the full design this implements.

enum Rarity { COMMON, RARE, UNIQUE }
enum EffectType { STAT_DELTA, TRIGGERED_ABILITY }

@export var id: String = ""
@export var title: String = ""
@export_multiline var description: String = ""
## Toggle a card in/out of the eligible pool without deleting the file.
@export var active: bool = true

@export var rarity: Rarity = Rarity.COMMON
## Higher = RARER. Selection probability is proportional to 1/rarity_weight,
## NOT to rarity_weight directly -- e.g. common=1, rare=5, unique=10 means
## common cards are 5x as likely to be offered as rare, and 10x as likely as
## unique. This is an inverted convention from typical "weight" systems --
## intentional (matches how these numbers were originally specified), but
## easy to get backwards, so don't "fix" it without re-reading this comment.
@export var rarity_weight: float = 1.0

## -1 = permanent for the rest of the run. N = applies for N levels then
## expires (GameManager decrements this each advance_level() call).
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
