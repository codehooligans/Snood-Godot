# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project overview

A Godot 4.7 game **inspired by** the classic PC game Snood — not a strict clone. The core match-and-pop loop follows Snood's rules (hex-offset grid, color matching, ceiling advance), but the meta-game (level progression, a roguelike-style card/perk system between levels) is our own design, described in full below.

The core gameplay loop is implemented and playable: board grid with matching/connectivity/gravity, an aim-and-fire launcher, a ceiling-advance mechanic, a main menu, level progression with win/lose conditions, and a roguelike-style card/perk system between levels (Phase 1 of [Planned: level progression & card system](#planned-level-progression--card-system) below — fully built; Phase 2, banked/triggered special cards, is not).

Not yet built: real per-character artwork (still placeholder `icon.svg` + tint), and special Snood piece types (blockers/wildcards/area-clear pieces beyond the 7 regular colors) — see [Planned: special Snood pieces](#planned-special-snood-pieces) below, not yet scheduled to a phase.

Snood piece data (names, likely colors/personalities) was sourced from the Snood Wiki and used to create the initial per-character scenes in `snoods/`.

### Target platforms

Built with more than one release target in mind:
- Standalone desktop (macOS confirmed working) — keyboard, mouse, and controller
- Web export (itch.io-style hosting)
- Steam Deck
- Possibly native iOS, longer-term

Consequences for how we write code:
- **Input must go through Godot's Input Map (actions), not hardcoded key/button checks.** e.g. define a `fire` action and check `Input.is_action_pressed("fire")` rather than checking `MOUSE_BUTTON_LEFT` directly, so a controller or touch binding can be added later without touching game logic. This applies going forward; existing hardcoded checks (`KEY_R` for restart, raw `MOUSE_BUTTON_LEFT` in the launcher) should be migrated when touched.
- Prefer click/tap-driven UI flows over keyboard-only shortcuts — keyboard shortcuts can exist as a bonus on desktop, but should never be the *only* way to do something (restart, menu navigation, etc.).
- **Known unsolved gap:** the board is currently a fixed-pixel layout (11 columns per row at 64px tiles, sized for a landscape desktop window). This will not fit an iPhone-portrait aspect ratio as-is. Responsive/adaptive layout is a real, separate piece of future work — don't assume it's solved, and don't try to solve it incidentally while working on something else.

## Godot install and commands

Godot 4.7.1 is installed at `/Applications/Godot_v4.7.1-stable.app`. The CLI binary is inside the app bundle:

```
/Applications/Godot_v4.7.1-stable.app/Contents/MacOS/Godot
```

Common invocations (run from the project root):

- Open the project in the editor: `/Applications/Godot_v4.7.1-stable.app/Contents/MacOS/Godot --editor --path .`
- Run the project's main scene: `/Applications/Godot_v4.7.1-stable.app/Contents/MacOS/Godot --path .`
- Headless import/validation (useful after adding/renaming resources, no window): `/Applications/Godot_v4.7.1-stable.app/Contents/MacOS/Godot --headless --path . --import`
- Check a script/project for errors without running it: `/Applications/Godot_v4.7.1-stable.app/Contents/MacOS/Godot --headless --path . --check-only`

Note: if the editor is already open on this project, `--check-only` (and other headless invocations) will hang waiting on the project lock rather than failing fast — close the editor first, or just read errors from the open editor's Output panel instead.

There is no build system, linter, or test suite configured yet. Do not invent tooling that isn't present — if tests are added later, update this section.

## Project configuration notes (`project.godot`)

- `config/features` targets Godot **4.7** with the **GL Compatibility** renderer (used for both desktop and mobile) — favor APIs/nodes compatible with this renderer rather than the Forward+ renderer.
- `3d/physics_engine="Jolt Physics"` is set, but the game is entirely 2D (`Area2D`, `Sprite2D`, `CollisionShape2D`). This is a Godot default left in place, not an active dependency.
- `window/size/viewport_width` / `viewport_height` are set explicitly (currently 816×1064) and have been tuned several times alongside board/HUD layout changes — treat them as part of the layout, not incidental, when adjusting board geometry.

## Current architecture

- **`scripts/autoload/game_manager.gd`** (autoload `GameManager`) — global cross-cutting state: `PieceColor` enum, piece scene registry, score, current/next piece queue, game-over/level-complete flags, ceiling-advance shot counter, level progression (`current_level`, the baseline curve, `active_modifiers` from picked cards), the card pool/draw/pick logic, and `color_counts` (a live tally of how many settled pieces of each color are on the board, kept in sync by Board — see below). `_random_color()` restricts the piece queue to colors still present on the board, so a freshly-fired piece is never a color with zero existing match targets. Board and Launcher only touch GameManager for this kind of shared state; they don't reference each other except where noted.
- **`scripts/board/board.gd`** (`Board`, instanced in `scenes/board/Board.tscn`) — owns the hex-offset grid (`Dictionary[Vector2i, Piece]`), coordinate math, neighbor/connectivity logic (flood-fill matching, floating-piece detection), gravity, and the ceiling-advance mechanic. Every row is `COLS_PER_ROW` (11) wide now — rows only differ by the half-tile `x_offset` that alternates with parity (one row flush-left with a half-tile gap on the right, the next flush-right with the gap on the left), matching the reference Snood layout rather than the earlier 12-wide/11-wide alternation. Key detail: a piece's grid coordinate is permanent once placed — `ceiling_offset` (not the stored row) represents "rows inserted above," applied only when computing a piece's rendered Y position and its effective distance from the ceiling; a row's parity/alignment is fixed forever by its own row number and never gets reinterpreted as the ceiling advances. (An earlier version keyed x_offset off the *effective* row and also had different column counts per parity, which meant a row's width could flip and pieces could get squeezed/overlapped — both problems are gone now that every row has the same column count.) Also owns both win-condition checks (board-empty, survive-N-advances), the `DangerZone` visual (repositioned dynamically to track `GameManager.effective_safe_row_count()` — see the card system below, since cards can move it), and reads `GameManager.effective_*()` for its per-level parameters rather than hardcoded constants.
- **`scripts/launcher/launcher.gd`** (`Launcher`, instanced in `scenes/launcher/Launcher.tscn`) — aiming, firing, wall-bounce, and landing/snap-to-grid. Holds a direct `board` reference (grid queries need to be synchronous); calls `GameManager.register_shot_fired()` only *after* a piece has fully landed and settled (not at fire-time — firing mid-flight must never let a ceiling advance land while a piece is still in the air). Freezes on both `is_game_over` and `is_level_complete`.
- **`scripts/piece/piece_base.gd`** (`Piece`, attached to the one shared `scenes/piece/Piece.tscn`) — per-piece state (idle/flying/popping/falling), the pop/fall tween animations, and `apply_definition()` (applies a `PieceDefinition`'s texture/tint/color at instantiation time). Grid placement and matching logic live in Board, not here.
- **`scripts/pieces/piece_definition.gd`** (`PieceDefinition`, a `Resource`) and **`scripts/pieces/piece_definition_library.gd`** (`PieceDefinitionLibrary`, a stateless loader) — see [Piece scenes and colors](#piece-scenes-and-colors-scenespiecepiecetscn-resourcespieces) below. `.tres` files live in `resources/pieces/`.
- **`scripts/cards/card.gd`** (`Card`, a `Resource`) and **`scripts/cards/card_library.gd`** (`CardLibrary`, a stateless loader) — see [Card system](#card-system) below. Card `.tres` files live in `resources/cards/`.
- **`scripts/ui/hud.gd`** (`Hud`, `scenes/ui/Hud.tscn`) — pure GameManager signal listener: level, next-drop countdown, score, active-modifiers summary, next-piece, game-over banner (+ Main Menu button), and the level-complete card picker (3 buttons built from `GameManager.draw_level_up_cards()`). Holds no game state of its own.
- **`scripts/ui/pause_menu.gd`** (`scenes/ui/PauseMenu.tscn`, instanced in `Main.tscn` after `Hud` so it draws on top) — Escape (`ui_cancel`, Godot's built-in default binding, no Input Map edits needed) toggles a real `get_tree().paused` pause, not just a visual overlay, so ceiling-advance timers and tweens actually freeze. Has `process_mode = ALWAYS` so it keeps receiving input while everything else is paused. Won't open over the game-over/level-complete overlays (they have their own flows). Its Main Menu button un-pauses *before* changing scenes — pause state is tree-wide and persists across `change_scene_to_file`, so leaving it true would freeze the menu too.
- **`scripts/main/main.gd`** (`scenes/main/Main.tscn`) — top-level scene wiring Board/Launcher/Hud/PauseMenu together; also owns a bonus desktop-only `R` shortcut on the game-over screen (navigates to the main menu, same as the button — see multi-platform note above, this is a supplement to the click flow, not a replacement).
- **`scripts/menu/main_menu.gd`** (`scenes/menu/MainMenu.tscn`, the `run/main_scene` entry point) — Play/Settings/Quit. Play calls `GameManager.reset_game()` *before* changing scene, since GameManager is an autoload and persists across scene changes — a fresh run has to be reset explicitly rather than relying on scene reload to clear old state.

**Multi-input note learned during implementation:** Godot's `Button`/`Control` focus system already handles mouse, touch, and (with focus navigation) gamepad/keyboard input natively — the main menu and card-picker UI didn't need any Input Map work to be multi-input-friendly, because they're built from standard `Button` nodes rather than raw input checks. The Input Map migration called out above only matters for gameplay input that isn't going through Godot's UI system (the launcher's aim/fire).

## Piece scenes and colors (`scenes/piece/Piece.tscn`, `resources/pieces/`)

**Resource-ified as of 2026-07-27** — this replaced the old one-scene-per-color setup. All 7 regular colors now share a single scene, `scenes/piece/Piece.tscn`:

```
Area2D (root, "Piece", script = piece_base.gd)
├── Sprite2D          — texture/modulate applied at runtime, not baked in
└── CollisionShape2D  — RectangleShape2D, size (126, 126)
```

A `PieceDefinition` resource (`scripts/pieces/piece_definition.gd`) holds the *visual* data for one `GameManager.PieceColor` — `piece_color`, `display_name`, `texture`, `tint` — authored as individual `.tres` files in `resources/pieces/` (one per color), editable in the Inspector exactly like `Card`. `PieceDefinitionLibrary` (mirrors `CardLibrary`) scans that folder at startup; `GameManager` caches the result and exposes `create_piece(color)`, which instantiates the shared scene and applies the matched definition via `Piece.apply_definition()`. **Board and Launcher must always create pieces through `GameManager.create_piece()`, never by instantiating `PIECE_SCENE` directly** — that's what guarantees a piece never ends up without its texture/tint applied.

All pieces still reuse the placeholder `icon.svg` texture (128×128 source; scaled down to fit the board's 64px tiles) and are distinguished only by `tint` — swapping in real per-character art later just means changing each `PieceDefinition.texture` field, no scene/script changes needed. `piece_color` on `Piece` itself is no longer `@export` (there's only one shared scene now, so nothing would ever set it per-instance in the Inspector) — it's set programmatically by `apply_definition()`.

The old per-color scenes (`snoods/snood_*.tscn`, one each for Geji/Jake/Midoribe/Mildred/Spike/Sunny/Zod) were deleted 2026-07-27, once the project had a real git repo/commit to fall back on (they weren't referenced anywhere in code by that point anyway). Current roster/colors (now living in `resources/pieces/*.tres` instead):

| Color | Display name | Tint |
|---|---|---|
| `GEJI` (0) | Geji | light blue |
| `JAKE` (1) | Jake | white (no tint) |
| `MIDORIBE` (2) | Midoribe | gray |
| `MILDRED` (3) | Mildred | dark slate |
| `SPIKE` (4) | Spike | purple |
| `SUNNY` (5) | Sunny | yellow/gold |
| `ZOD` (6) | Zod | red |

## Planned: level progression & card system

**Phase 1 is implemented** (main menu, level progression, common/rare/unique weighted cards with durations, the card-picker UI, Game Over → Main Menu). The design below is still the accurate reference for how it works — treat it as documentation of the current system, not just a future plan. **Phase 2 (triggered/banked ability cards) is not implemented.**

### Win / lose conditions (per level)

- **Lose**: a settled piece reaches the level's effective `safe_row_count` (the `DangerZone` line — visually repositioned to match, see `Board._update_danger_zone()`).
- **Win**: whichever happens first —
  - the board becomes completely empty (`Board.grid` empty), or
  - the player survives a fixed number of ceiling advances without losing. This target is **4 advances, and does not scale with level** — difficulty comes from the baseline curve and cards below, not from a growing survive-target.

**Final-stretch sequencing (implemented 2026-07-28):** reaching `ADVANCES_TO_WIN` survived advances does *not* end the level immediately. `GameManager.register_ceiling_survived()` (called by `Board.advance_ceiling()` after the Nth row insert resolves without a loss) just records the survival — `trigger_level_complete()` is deliberately not called there. Instead, `register_shot_fired()` checks `ceiling_advances_survived >= ADVANCES_TO_WIN` when the shot counter would otherwise trigger a *5th* ceiling advance: if so, it calls `trigger_level_complete()` directly instead of inserting another row. Net effect: the player gets one full `effective_shots_between_drops()` cycle to actually play against the final inserted row before the level ends, instead of the row appearing and the level ending in the same instant (the previous behavior, which read as pointless since the last row was never actually played against). `Hud`'s "Next Drop: N" label switches to **"Final Shots: N"** for that last stretch (same `shots_until_ceiling` countdown, just re-labeled) once `ceiling_advances_survived >= ADVANCES_TO_WIN` (i.e. `Drops Left: 0`), via `Hud._refresh_next_drop_label()`.

### Baseline per-level curve (group-based, revised 2026-07-27)

Rows and shots-between-drops move in **`GameManager.LEVEL_GROUP_SIZE`-level blocks** (currently 3: levels 1-3 are group 0, 4-6 are group 1, 7-9 are group 2, ...), not every single level — kept as one named constant specifically so the block size can change later (to 4, 5, ...) without touching the formulas. Reasoning: with only 10 safe rows and 1 failure row in this layout, adding a row *every* level would leave fewer than 10 meaningful levels before the board is unplayable, and the player needs at least half the safe rows open at all times just to aim — see the row math below.

- **`starting_rows`**: `BASE_STARTING_ROWS (3) + group_index`, capped at `+MAX_ROW_GROUPS (3)` — so it steps 3→3→3 (group 0), 4→4→4 (group 1), 5→5→5 (group 2), then caps at 6 forever from group 3 (level 10) on. Floored at `MIN_STARTING_ROWS = 2` if a card pushes it down.
- **`shots_between_drops`**: each group's *starting* value is `BASE_SHOTS_BETWEEN_DROPS (10) - group_index`, then decreases by 1 per level within that group. So group 0 is 10/9/8, group 1 is 9/8/7, group 2 is 8/7/6, etc. Floored at `MIN_SHOTS_BETWEEN_DROPS = 4`. **Deliberately not** a reset back to 10 every group — that would be a predictable, gameable "free relief" every 3 levels forever. One visible consequence: there's a small "uptick" at every group boundary relative to the immediately preceding level (e.g. level 6 = 7, level 7 = 8) — not a bug, it falls directly out of "each group starts 1 lower than the *previous group's start*," not 1 lower than where the previous group ended.
- **`safe_row_count`**: begins at `BASE_SAFE_ROW_COUNT (10)`, does not drift with level at all — only cards move it, capped at `+MAX_SAFE_ROW_COUNT_GROWTH (2)`, i.e. never above 12.

**Where these numbers come from**: with this layout's 10 safe rows + 1 failure row, the player needs at least half (5) of the safe rows to stay open for aiming room. That splits into a max `+3` for starting-rows growth and max `+2` for safe-row-count growth (3+2=5), which is exactly `MAX_ROW_GROUPS` and `MAX_SAFE_ROW_COUNT_GROWTH` above. If this board size ever changes (different platform, different tile size), these caps need re-deriving from the same "half the rows stay open" rule, not just copied over.

Score is **not** reset between levels; only per-level board state resets (grid, ceiling offset, shot counter seeded from that level's `shots_between_drops`).

### Card system

**Data model** — a `Card` is a custom Godot `Resource` (`scripts/cards/card.gd`, `class_name Card`), authored as individual `.tres` files in `res://resources/cards/`. Each file is fully editable in the Inspector — no code changes needed to add a common/rare stat-delta card:

```gdscript
extends Resource
class_name Card

enum Rarity { COMMON, RARE, UNIQUE }
enum EffectType { STAT_DELTA, TRIGGERED_ABILITY }

@export var id: String
@export var title: String                       # e.g. "+2 Shots, +2 Rows"
@export_multiline var description: String
@export var active: bool = true                  # toggle in/out of the pool without deleting the file

@export var rarity: Rarity = Rarity.COMMON
## Weight is derived from rarity, not authored per-card -- see RARITY_WEIGHTS
## below and get_rarity_weight(). Higher = RARER. Selection probability is
## proportional to 1/weight, not to weight directly -- e.g. common=1, rare=5,
## unique=10 means common cards are 5x as likely to be offered as rare, and
## 10x as likely as unique. This is an inverted convention from typical
## "weight" systems -- intentional, matches how these numbers were specified,
## but easy to get backwards, so don't "fix" it without re-reading this comment.
const RARITY_WEIGHTS: Dictionary[Rarity, float] = {
	Rarity.COMMON: 1.0, Rarity.RARE: 5.0, Rarity.UNIQUE: 10.0,
}
func get_rarity_weight() -> float:
	return RARITY_WEIGHTS.get(rarity, 1.0)

## Hard eligibility gate, independent of rarity weighting -- a card is never
## offered before this level, full stop. Needed because a rarity weight only
## makes a card *statistically* rare, it never guarantees "not before level N"
## on its own (a low-probability event can still happen on level 1).
@export var min_level: int = 1

const DURATION_PERMANENT: int = -1
## Resolved into a concrete countdown at pick-time, based on how many levels
## remain in the current LEVEL_GROUP_SIZE-level group (see GameManager
##._apply_card()) -- lets one .tres mean "until this 3-level set ends"
## regardless of which level in the group it's picked on.
const DURATION_UNTIL_GROUP_END: int = -2
## DURATION_PERMANENT = permanent for the rest of the run.
## DURATION_UNTIL_GROUP_END = expires at the end of the current level group.
## N >= 0 = applies for N levels then expires (e.g. a card offering "+1 Shots
## Between Drops for 1 level" is just a separate .tres with duration_levels = 1
## -- no extra logic needed, the level-parameter calculation sums only
## currently-active modifiers).
@export var duration_levels: int = DURATION_PERMANENT

@export var effect_type: EffectType = EffectType.STAT_DELTA

@export_group("Stat Delta Effects")
@export var shots_between_drops_delta: int = 0
@export var starting_rows_delta: int = 0
@export var safe_row_count_delta: int = 0
@export var score_bonus_percent: float = 0.0

@export_group("Triggered Ability")
## Only used when effect_type == TRIGGERED_ABILITY. Matched against a small,
## hand-coded set of known ability IDs (Phase 2 -- see below). Unlike stat
## deltas, these need real game logic and can't be purely data-driven.
@export var ability_id: String = ""
```

A small loader scans `res://resources/cards/` at runtime, loads every `.tres`, and filters to `active == true` **and** `current_level >= min_level` — that's the eligible pool for the current level. Level-up offers 3 cards drawn from this pool via weighted random *without replacement*, using `1 / card.get_rarity_weight()` as each card's draw weight.

**Duration-variant card families** — rather than one fixed-duration version of a stat-delta card, the same effect is cloned across up to 3 `.tres` files (different `id`, same delta) at different rarity/duration/gate combinations, so short-lived versions show up often and permanent versions stay rare and late-game:
1. **1-level** (e.g. `rows_minus1_1level.tres`, `shots_plus1_1level.tres`) — `COMMON`, `duration_levels = 1`. Expires after the very next level.
2. **Until group end** (e.g. `rows_minus1_group.tres`, `shots_plus1_group.tres`) — `COMMON`, `duration_levels = Card.DURATION_UNTIL_GROUP_END`. Expires when the current `LEVEL_GROUP_SIZE`-level group ends, regardless of when in the group it was picked.
3. **Permanent** (`rows_minus1.tres`, `shots_plus1.tres`) — `RARE`, `duration_levels = Card.DURATION_PERMANENT`, `min_level = 9`. Lasts the rest of the run, but hard-gated so it can't appear before level 9 — a rarity weight alone can't guarantee that, since even a low-probability draw can land early by chance, hence the separate `min_level` gate.

So far only `rows_minus1` and `shots_plus1` have been split into this 3-tier family (the two effects that actually interact with the group-based level curve above); other cards (`bonus_points_10`, `combo_shots_rows`, `danger_buffer_plus1`, `extra_life`) remain single-variant.

**Unique-card specifics:**
- A `UNIQUE` card can only ever be **picked** once per run (not just offered once) — once picked, it's removed from the pool for the rest of the run.
- If offered but *not* picked, it goes on a **randomized** cooldown (not a fixed number of levels — e.g. `randi_range(8, 15)`) before it's eligible to be offered again, so its reappearance isn't predictable.
- It's still subject to its (low) rarity weight on top of that cooldown — it could in principle appear as early as level 2 (subject to `min_level`), per the design goal of not being predictable.

**Applying cards**: run-state keeps a list of active modifiers (each card's stat deltas + remaining duration, decremented/pruned at each level transition). A level's *effective* parameters = baseline curve value + sum of all currently-active modifier deltas, then clamped to the same bounds as the baseline.

**Level-complete flow**: winning a level pauses on a "Level Complete" popup showing 3 drawn cards; clicking one applies it and advances to the next level's setup.

**Future card ideas (brainstormed, not yet authored):**
- A trade-off card like "+2 Shots Between Drops, but no aim-line preview for 2 levels" — plays on an actual mechanic (`Launcher`'s aim line) rather than just a number, which none of the current starter cards do. Needs a new `Card` field (something like `disable_aim_line: bool` or a duration-scoped visibility flag) and `Launcher._update_aim_line()` to check it — not a stat delta, so don't shoehorn it into the existing numeric fields.
- A card that changes the match threshold (`Board.MIN_MATCH_SIZE`, currently a flat constant `3`) up or down — e.g. "-1 to Match" (pop pairs, a strong buff) or "+1 to Match" (need 4+, a real difficulty spike, presumably paired with a benefit as a trade-off card). Unlike the aim-line idea, this one *does* fit the existing numeric-delta pattern directly: add `min_match_size_delta` to `Card`, add `GameManager.effective_min_match_size()` alongside the other `effective_*()` accessors, and have `Board` read it instead of the hardcoded constant in `get_connected_group()`/`resolve_attachment()`. Would need a floor (2, so it can never require popping single pieces) and probably a soft ceiling (~5-6, so matches don't become effectively impossible).

### Main menu & game-over flow

- New entry scene (`scenes/menu/MainMenu.tscn` or similar) becomes `run/main_scene`, replacing `Main.tscn` as the direct entry point. Buttons: **Play** (loads the game scene), **Settings** (placeholder screen, "nothing here yet" — real content TBD later), **Quit**.
- Game Over screen: click-based **"Main Menu"** button replaces/supplements the current "Press R to Restart" text — from Main Menu, Play starts a fresh run. (Per the multi-platform note above, this should be built on the Input Map / button click, not a raw key check.)

### Phase 1 — done

Main menu (Play/Settings-placeholder/Quit), level-progression state (baseline curve + clamping, win/lose conditions above), the common/rare/unique weighted card system with durations and `min_level` gating, the level-complete card-picker UI, and the Game Over → Main Menu flow. Starter pool: `resources/cards/*.tres` (11 cards, including `extra_life.tres` authored with `active = false` as a placeholder for Phase 2, and the `rows_minus1`/`shots_plus1` 3-tier duration families). First thing to verify by actually playing: win a level, confirm the 3 offered cards render correctly, pick one, confirm the next level reflects the change.

### Phase 2 (not started)

Triggered/banked ability cards (`EffectType.TRIGGERED_ABILITY`) — e.g. **"Extra Life"** (cancels the next game-over instead of ending the run, consuming itself) and **"Clean the Bottom Row"**. These need bespoke hooks at their trigger points (e.g. `GameManager.trigger_game_over()` checking a `banked_abilities: Array[String]` list before actually ending the game) and were deferred so Phase 1's core loop shipped and got tested first.

**Another Phase-2-shaped card idea (2026-07-27, not built):** a milestone score bonus based on cumulative pieces cleared *by the player's own shots* — specifically, per shot: the match-popped count (`pop_group()`'s `coords.size()`) plus any pieces that fall as a direct consequence of that same shot (`drop_floating()`'s `floating.size()`), summed across the whole run, with a one-time bonus at thresholds like 5/10/15. Two things needed before this can be built: (1) a new cumulative counter — nothing currently tracks a running total of pieces cleared, only `score` itself accumulates; (2) a new effect shape, since "one-time bonus when a counter crosses a threshold" doesn't fit `STAT_DELTA` (continuous per-level modifier) — it's closer to `TRIGGERED_ABILITY` but with a counter-threshold trigger instead of a game-over-cancellation trigger.

## Planned: special Snood pieces

**Not yet scheduled to a phase** — captured here so it doesn't get lost, per the same "when we get a chance" priority as everything else in this section. The design below is decided and ready to implement once it's picked up; do not start building without confirming in conversation first that this is the phase being worked on.

### What "special Snoods" means here

The 7 regular pieces (`snoods/`) are the ones you launch and match by color. Classic Snood also has non-regular pieces that appear *on the board* or otherwise affect play. The initial 4-piece set below is sourced from the user's own notes (2026-07-29), refining/superseding the earlier speculative 2026-07-26 web-search list:
- **Numbskull** — a color-less blocking piece.
- **Wild Card** — opportunistically joins an adjacent match on landing.
- **Rowbuilder ("Rowf")** — converts a 5-wide span of the landed row to one color.
- **Cutter ("Stone")** — clears its immediate neighbors, then is consumed.

### Direction agreed so far

- Architect these the same way as the card system: definable as Godot `Resource` files (a `SpecialSnood`-style resource, analogous to `Card`) in their own folder, editable in the Inspector without code changes for anything that's a simple behavior. Identity is string-`id`-based (not the `PieceColor` enum) — see "Related, done" below for why.
- Same inverted rarity-weight convention as cards (higher weight = rarer, probability ∝ `1/weight` — see `Card.get_rarity_weight()`) — special pieces should show up less often than the 7 regular colors. Actual weight numbers are TBD at implementation time; the two pools below are tuned independently.
- **Two separate spawn pools, not one** (corrects an earlier assumption that all specials would be shooter-only): Numbskull is the one exception that spawns via the **board-fill pool** — `Board._fill_starting_rows()` / the ceiling-advance row fill (`_fill_row()`) — rarely, alongside the 7 regular colors. Wild Card, Rowbuilder, and Cutter are **shooter-only**, rarely replacing what would otherwise be loaded into the launcher's current/next queue (`GameManager.current_piece_color`/`next_piece_color`). This means `GameManager`'s piece-queue logic needs its own weighted-rare draw for the shooter pool, and `Board`'s row-fill needs a separate weighted-rare draw of its own for Numbskull — two distinct pools, not a shared one.
- Special pieces are **exempt from `GameManager.color_counts`** and the "only queue colors present on the board" rule (`_random_color()`) — confirmed by construction, since none of the four are a `PieceColor` at all.

### Piece designs (decided 2026-07-29, ready to implement when scheduled)

**Numbskull** — board-fill pool only.
- Cannot be matched/popped directly by color; excluded from `get_connected_group()`'s color-match eligibility entirely.
- Removal is purely structural, no bespoke mechanic: once none of its neighbors keep it connected to the ceiling, it falls via the same floating-piece/gravity check (`drop_floating()`) that already applies to every other piece. It still needs to count as a valid traversal node in the connectivity/floating check (so pieces beyond it aren't miscounted as floating) even though it's excluded from color-match grouping.

**Wild Card** — shooter pool only.
- On landing, checks its immediate neighbors for existing eligible match groups (same-color groups of size ≥ `MIN_MATCH_SIZE`, not counting the Wild Card itself).
- Exactly one eligible color adjacent: joins that group, and the combined group (Wild Card included) pops together.
- Multiple eligible colors adjacent (e.g. a Jake pair and a Zod pair both touching it): which single group it joins is randomized — it never joins/pops more than one color's group at once.
- No eligible adjacent group at landing: fizzles immediately into an ordinary piece of a randomly chosen regular color. There is no lingering "wild" state — the special behavior only ever evaluates once, at the instant it lands — so `get_connected_group()`'s flood-fill logic never needs to treat any piece as permanently color-agnostic.

**Rowbuilder ("Rowf")** — shooter pool only.
- On landing, picks one random regular color, then converts every *existing* piece (including Numbskulls) within a 5-column-wide span of the landed row to that color. Currently-empty cells within the span are left empty — the effect only converts pieces that are already there, it doesn't spawn new ones into gaps.
- The span is simply the landing column plus the 2 columns to its left and 2 to its right (5 total, no shifting/re-centering logic). Near a row edge, whichever of those columns don't exist are just clipped/ignored — e.g. landing at column 0 only affects columns 0-2 (3 columns, not 5). Deliberately the simple version over the earlier "shift to stay in-bounds" idea — not worth the extra complexity.
- After conversion, run the normal match/pop resolution (`get_connected_group()` / `pop_group()` / `drop_floating()`) exactly as after any other placement — the now-uniform-colored cells will typically pop immediately via the standard 3+-match check, cascading into the usual gravity drop. The conversion step is the only new mechanic; everything downstream reuses existing Board logic unchanged.

**Cutter ("Stone")** — shooter pool only.
- On landing, clears every piece within a 1-tile radius (immediate hex-neighbors only — a fixed radius, not scaled to board size), then the Cutter itself is also removed (fully consumed, one-shot like a classic bomb piece).
- Cleared neighbors feed into the same scoring/`drop_floating()` cascade as a normal pop.

**Future idea, not scheduled:** a "Cross" variant of Rowbuilder — instead of a 5-wide horizontal span, converts the landing piece's up/down/left/right immediate neighbors plus itself (a plus-shape) to one random color. Noted for later, not part of the initial 4-piece set.

### Related, done: resource-ify the regular 7 pieces

**Implemented 2026-07-27** — see [Piece scenes and colors](#piece-scenes-and-colors-scenespiecepiecetscn-resourcespieces) above for the current architecture (one shared `Piece.tscn`, `PieceDefinition` resources in `resources/pieces/`, `GameManager.create_piece()`). This was done specifically as a prerequisite for the special-pieces work above — the intent is that special pieces reuse this same rendering path (shared scene + resource-driven visuals) rather than inventing a second one, even though their *identity* system will be different (string id, not the `PieceColor` enum — see the `PieceDefinition` script comment and the identity-architecture note below for why).

**Deliberately keeping `PieceColor` as an enum, not converting it to a dynamic/folder-scanned identity like `Card.id`.** The question came up (2026-07-27) of whether `PieceColor` itself should be replaced by scanning `resources/pieces/` at load time, the same way `CardLibrary` scans for cards. Decided against it: `PieceColor` is load-bearing well beyond visual data — `Board`'s grid, `GameManager.color_counts`, the flood-fill matching (`piece_color == target_color`), several typed `Dictionary[PieceColor, ...]`s, signal signatures — and the 7-color roster is a fixed, closed set by design, not something expected to grow. Converting all of that to string-keyed identity would touch most of the core matching code for no real benefit, since nothing needs the regular colors to be extensible.

**Where dynamic loading actually belongs is the special pieces above.** Those *are* meant to grow over time and *do* need per-piece settings the regular 7 don't (which spawn pool, rarity weight, behavior type). So the special-piece pool should get its **own** dynamic, folder-scanned, string-id system — mirroring `CardLibrary`, entirely separate from `PieceColor` — rather than trying to unify both piece kinds under one dynamic identity system built around today's enum. `Board`/`Launcher`/`GameManager` will eventually need to handle both: enum-keyed regular pieces (matched by color) and string-id-keyed special pieces (which, per the piece designs above, are only ever matched by color transiently — Wild Card at landing, Rowbuilder's converted cells — never as a permanent flood-fill exception).
