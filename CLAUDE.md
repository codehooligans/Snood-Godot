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
- **Known unsolved gap:** the board is currently a fixed-pixel layout (12/11 alternating columns at 64px tiles, sized for a landscape desktop window). This will not fit an iPhone-portrait aspect ratio as-is. Responsive/adaptive layout is a real, separate piece of future work — don't assume it's solved, and don't try to solve it incidentally while working on something else.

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
- `window/size/viewport_width` / `viewport_height` are set explicitly (currently 848×880) and have been tuned several times alongside board/HUD layout changes — treat them as part of the layout, not incidental, when adjusting board geometry.

## Current architecture

- **`scripts/autoload/game_manager.gd`** (autoload `GameManager`) — global cross-cutting state: `PieceColor` enum, piece scene registry, score, current/next piece queue, game-over/level-complete flags, ceiling-advance shot counter, level progression (`current_level`, the baseline curve, `active_modifiers` from picked cards), the card pool/draw/pick logic, and `color_counts` (a live tally of how many settled pieces of each color are on the board, kept in sync by Board — see below). `_random_color()` restricts the piece queue to colors still present on the board, so a freshly-fired piece is never a color with zero existing match targets. Board and Launcher only touch GameManager for this kind of shared state; they don't reference each other except where noted.
- **`scripts/board/board.gd`** (`Board`, instanced in `scenes/board/Board.tscn`) — owns the hex-offset grid (`Dictionary[Vector2i, Piece]`), coordinate math, neighbor/connectivity logic (flood-fill matching, floating-piece detection), gravity, and the ceiling-advance mechanic. Key detail: a piece's grid coordinate is permanent once placed — `ceiling_offset` (not the stored row) represents "rows inserted above," applied only when computing a piece's rendered Y position and its effective distance from the ceiling. This means a row's width/alignment (12-wide vs. 11-wide, from the hex offset) is fixed forever by its own row number and never gets reinterpreted, which avoids pieces getting squeezed or overlapped as the ceiling advances (an earlier implementation got this wrong — see the comments on `cols_in_row`/`grid_to_local` if this needs revisiting). Also owns both win-condition checks (board-empty, survive-N-advances) and reads `GameManager.effective_*()` for its per-level parameters rather than hardcoded constants.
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

The old per-color scenes (`snoods/snood_*.tscn`, one each for Geji/Jake/Midoribe/Mildred/Spike/Sunny/Zod) are no longer referenced anywhere in code as of this change, but haven't been deleted — this project has no git history to fall back on, so removing them was left as an explicit decision for the user rather than done automatically. Current roster/colors (now living in `resources/pieces/*.tres` instead):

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

- **Lose**: unchanged from today — a settled piece reaches the level's effective `safe_row_count` (danger line).
- **Win**: whichever happens first —
  - the board becomes completely empty (`Board.grid` empty), or
  - the player survives a fixed number of ceiling advances without losing. This target is **4 advances, and does not scale with level** — difficulty comes from the baseline curve and cards below, not from a growing survive-target.

### Baseline per-level curve

Independent of any card the player has picked, every level automatically drifts harder than the last:
- `starting_rows`: begins at 3 (level 1), **+1 per level**, clamped to `[1, floor(safe_row_count * 2/3)]` — currently `[1, 6]`.
- `shots_between_drops` (ceiling-advance cadence): begins at **10** (level 1), **-1 per level**, floored at **4** (never allowed to reach a point where the player can't realistically react).
- `safe_row_count`: begins at 10, does not drift on its own — only cards move it.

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
## Higher = RARER. Selection probability is proportional to 1/rarity_weight,
## not to rarity_weight directly -- e.g. common=1, rare=5, unique=10 means
## common cards are 5x as likely to be offered as rare, and 10x as likely as
## unique. This is an inverted convention from typical "weight" systems --
## intentional, matches how these numbers were specified, but easy to get
## backwards, so don't "fix" it without re-reading this comment.
@export var rarity_weight: float = 1.0

## -1 = permanent for the rest of the run. N = applies for N levels then
## expires (e.g. a card offering "+1 Shots Between Drops for 3 levels" is
## just a separate .tres with duration_levels = 3 -- no extra logic needed,
## the level-parameter calculation sums only currently-active modifiers).
@export var duration_levels: int = -1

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

A small loader scans `res://resources/cards/` at runtime, loads every `.tres`, and filters to `active == true` — that's the eligible pool. Level-up offers 3 cards drawn from this pool via weighted random *without replacement*, using `1 / rarity_weight` as each card's draw weight.

**Unique-card specifics:**
- A `UNIQUE` card can only ever be **picked** once per run (not just offered once) — once picked, it's removed from the pool for the rest of the run.
- If offered but *not* picked, it goes on a **randomized** cooldown (not a fixed number of levels — e.g. `randi_range(8, 15)`) before it's eligible to be offered again, so its reappearance isn't predictable.
- It's still subject to its (low) `rarity_weight` on top of that cooldown — it could in principle appear as early as level 2, per the design goal of not being predictable.

**Applying cards**: run-state keeps a list of active modifiers (each card's stat deltas + remaining duration, decremented/pruned at each level transition). A level's *effective* parameters = baseline curve value + sum of all currently-active modifier deltas, then clamped to the same bounds as the baseline.

**Level-complete flow**: winning a level pauses on a "Level Complete" popup showing 3 drawn cards; clicking one applies it and advances to the next level's setup.

**Future card ideas (brainstormed, not yet authored):**
- A trade-off card like "+2 Shots Between Drops, but no aim-line preview for 2 levels" — plays on an actual mechanic (`Launcher`'s aim line) rather than just a number, which none of the current starter cards do. Needs a new `Card` field (something like `disable_aim_line: bool` or a duration-scoped visibility flag) and `Launcher._update_aim_line()` to check it — not a stat delta, so don't shoehorn it into the existing numeric fields.
- A card that changes the match threshold (`Board.MIN_MATCH_SIZE`, currently a flat constant `3`) up or down — e.g. "-1 to Match" (pop pairs, a strong buff) or "+1 to Match" (need 4+, a real difficulty spike, presumably paired with a benefit as a trade-off card). Unlike the aim-line idea, this one *does* fit the existing numeric-delta pattern directly: add `min_match_size_delta` to `Card`, add `GameManager.effective_min_match_size()` alongside the other `effective_*()` accessors, and have `Board` read it instead of the hardcoded constant in `get_connected_group()`/`resolve_attachment()`. Would need a floor (2, so it can never require popping single pieces) and probably a soft ceiling (~5-6, so matches don't become effectively impossible).

### Main menu & game-over flow

- New entry scene (`scenes/menu/MainMenu.tscn` or similar) becomes `run/main_scene`, replacing `Main.tscn` as the direct entry point. Buttons: **Play** (loads the game scene), **Settings** (placeholder screen, "nothing here yet" — real content TBD later), **Quit**.
- Game Over screen: click-based **"Main Menu"** button replaces/supplements the current "Press R to Restart" text — from Main Menu, Play starts a fresh run. (Per the multi-platform note above, this should be built on the Input Map / button click, not a raw key check.)

### Phase 1 — done

Main menu (Play/Settings-placeholder/Quit), level-progression state (baseline curve + clamping, win/lose conditions above), the common/rare/unique weighted card system with durations, the level-complete card-picker UI, and the Game Over → Main Menu flow. Starter pool: `resources/cards/*.tres` (8 cards, including `extra_life.tres` authored with `active = false` as a placeholder for Phase 2). First thing to verify by actually playing: win a level, confirm the 3 offered cards render correctly, pick one, confirm the next level reflects the change.

### Phase 2 (not started)

Triggered/banked ability cards (`EffectType.TRIGGERED_ABILITY`) — e.g. **"Extra Life"** (cancels the next game-over instead of ending the run, consuming itself) and **"Clean the Bottom Row"**. These need bespoke hooks at their trigger points (e.g. `GameManager.trigger_game_over()` checking a `banked_abilities: Array[String]` list before actually ending the game) and were deferred so Phase 1's core loop shipped and got tested first.

## Planned: special Snood pieces

**Not yet scheduled to a phase** — captured here so it doesn't get lost, per the same "when we get a chance" priority as everything else in this section. Do not start building this without picking it up in conversation first; several design questions below are genuinely unresolved.

### What "special Snoods" means here

The 7 regular pieces (`snoods/`) are the ones you launch and match by color. Classic Snood also has non-regular pieces that appear *on the board* or otherwise affect play, sourced from the user's research (a 2026-07-26 web search, not directly verified against the original game):
- **Numbskull** — a blocking piece that can't be matched directly by color.
- **Wild Card** — matches with any Snood color.
- **Cutter** — clears an entire row/line.
- A bomb-like piece (exact name not recalled, "release-version-dependent" per the same search) that clears a wide area around where it lands, rather than a full row.
- Possibly a "Ghost" or other rare modifiers, described as varying by release version — the least concrete of the set.

### Direction agreed so far

- Architect these the same way as the card system: definable as Godot `Resource` files (a `SpecialSnood`-style resource, analogous to `Card`) in their own folder, editable in the Inspector without code changes for anything that's a simple behavior.
- Same inverted rarity-weight convention as cards (higher `rarity_weight` = rarer, probability ∝ `1/rarity_weight`) — special pieces should show up less often than the 7 regular colors.
- **Shooter-only spawn pool, separate from the board-fill pool.** These should never appear via `Board._fill_starting_rows()` / the ceiling-advance row fill (`_fill_row()`) — only ever loaded into the launcher's current/next queue, the same slots `GameManager.current_piece_color`/`next_piece_color` occupy today. This likely means `GameManager`'s piece-queue logic needs to draw from two pools (regular colors, weighted-rare specials) rather than one, which is a real change to `_random_color()`/`advance_piece_queue()`, not just new data.

### Open questions to resolve before implementation

- **Numbskull removal**: if it can't be matched by color, what *does* clear it — adjacent pops knocking it loose (gravity treats it like any other piece once its neighbors are gone), a minimum number of hits, or only a Cutter/bomb piece?
- **Wild Card semantics**: does it lock in as a specific color the instant it lands (simplest — reuse existing matching code unchanged), or does it stay "any color" permanently and get treated specially by `get_connected_group()`'s flood fill? The latter is a real change to core matching logic, not just a new piece type.
- **Cutter's "row"**: the board's row width alternates 12/11 (hex offset) and rows are keyed by a permanent raw row number with a `ceiling_offset` — "clear the entire row" needs a precise definition against that model (all pieces sharing the landed piece's raw row? Its current effective row?).
- **Bomb's radius**: fixed tile radius, or something scaled to board size?
- Do special pieces interact with `GameManager.color_counts` / the "only queue colors present on the board" rule at all, or are they exempt (they're not a `PieceColor`, so probably exempt by construction — worth confirming explicitly when this gets designed).

### Related, done: resource-ify the regular 7 pieces

**Implemented 2026-07-27** — see [Piece scenes and colors](#piece-scenes-and-colors-scenespiecepiecetscn-resourcespieces) above for the current architecture (one shared `Piece.tscn`, `PieceDefinition` resources in `resources/pieces/`, `GameManager.create_piece()`). This was done specifically as a prerequisite for the special-pieces work above — the intent is that special pieces reuse this same rendering path (shared scene + resource-driven visuals) rather than inventing a second one, even though their *identity* system will be different (string id, not the `PieceColor` enum — see the `PieceDefinition` script comment and the identity-architecture note below for why).

**Deliberately keeping `PieceColor` as an enum, not converting it to a dynamic/folder-scanned identity like `Card.id`.** The question came up (2026-07-27) of whether `PieceColor` itself should be replaced by scanning `resources/pieces/` at load time, the same way `CardLibrary` scans for cards. Decided against it: `PieceColor` is load-bearing well beyond visual data — `Board`'s grid, `GameManager.color_counts`, the flood-fill matching (`piece_color == target_color`), several typed `Dictionary[PieceColor, ...]`s, signal signatures — and the 7-color roster is a fixed, closed set by design, not something expected to grow. Converting all of that to string-keyed identity would touch most of the core matching code for no real benefit, since nothing needs the regular colors to be extensible.

**Where dynamic loading actually belongs is the special pieces above.** Those *are* meant to grow over time and *do* need per-piece settings the regular 7 don't (shooter-only spawn pool, rarity weight, behavior type). So the special-piece pool should get its **own** dynamic, folder-scanned, string-id system — mirroring `CardLibrary`, entirely separate from `PieceColor` — rather than trying to unify both piece kinds under one dynamic identity system built around today's enum. `Board`/`Launcher`/`GameManager` will eventually need to handle both: enum-keyed regular pieces (matched by color) and string-id-keyed special pieces (which may not even be matched by color at all — see the Wild Card/Numbskull open questions above).
