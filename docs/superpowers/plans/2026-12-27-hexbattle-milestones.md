# Hex & Dice — Phase 2 Milestones Implementation Plan

Date: 2026-12-27
Repo: /Users/teomiscia/web/hexbattle

Three milestones, one stacked PR each:

1. `feat/unit-animations` — sprite animations + combat effects
2. `feat/fog-of-war` — server-authoritative per-unit vision and terrain memory
3. `feat/tutorial` — first-run tutorial teaching move, attack, purchase

Verification for every milestone:
- `cd server && go test ./...`
- `cd client && flutter analyze`
- `cd client && flutter test`

## Milestone 1 — Sprite Animations & Combat Effects

### Task 1.1 — Animation controller (TDD)
Pure-Dart model in `client/lib/game/animation/animation_state.dart`:
- `UnitAnimState { idle, walk, attack, hit, death }`
- `AnimationClip` (frame count, seconds per frame, loop, next state on completion)
- `UnitAnimController` with `update(dt)`, state transitions (`moveTo`, `playAttack`,
  `playHit`, `playDeath`, `playIdle`), current frame, finished flag, and
  `movementProgress` easing for a move tween.
- Tests in `client/test/game/animation_state_test.dart` first.

### Task 1.2 — Animated sprite atlases
Extend `tools/generate_sprites.py`:
- Build a 128x128 RGBA atlas for each troop and structure with 4 rows × 4 frames
  of 32x32: rows = idle, walk, attack, death for troops; idle, active/pulse,
  attack/structure-fire, destroyed/captured for structures.
- Keep existing 32x32 base PNGs as row 0/frame 0 extraction.
- Save atlases next to base sprites as `*_atlas.png`.
- Run generator and inspect output dimensions.

### Task 1.3 — Load atlases + component state
In `HexGame`:
- Load each atlas with `images.load` and slice 16 regions into `Sprite`s using
  `Sprite(image, srcPosition: ..., srcSize: ...)`.
- Keep `troopSprites`/`structureSprites` as fallbacks; add
  `troopAtlas`/`structureAtlas` maps (`Map<UnitType, List<Sprite>>`, 16 entries).
- `TroopComponent` / `StructureComponent`:
  - accept optional atlas frames + animation controller;
  - idle loop, walk/attack one-shots, hit flash + shake, death collapse, fade;
  - move tween between old/new hex on `updateTroop` when hex changed (~300ms);
  - expose public state for tests (`animState`, `position`, `isFlashing`).
- `HexGame.updateGameState`: send existing components into animation states on
  hex change / HP drop, remove dead troops, and remove structures absent from
  state.
- Add pure-Dart tests for controller behavior and interpolation.

### Task 1.4 — Combat effects
- Extend `AttackArrowComponent` with `ProjectileStyle` per attacker type:
  bullet (marine), beam (sniper), bolt/plasma (hoverbike), shell/rocket (mech),
  structure emplacement.
- Spawn muzzle flash + hit flash and floating damage/miss/crit/fumble text
  (`FloatingTextComponent`), plus death collapse.
- Wire SFX via `AudioService` in `GameStateProvider` (move, hit, miss, death,
  purchase, capture, turn start).
- Pass attacker/defender unit types and combat details through the attack
  callback so effects match visuals.
- Add pure-Dart tests for projectile style selection and combat text wording.

### Task 1.5 — Fix analyzer blocker and verify
- Replace `print` in `client/lib/config/routes.dart` with `debugPrint`.
- Run server tests, `flutter analyze`, `flutter test`.
- Commit, push branch, open PR #1 against `main`.

## Milestone 2 — Server-Authoritative Fog of War

### Task 2.1 — Vision data
- Add `VisionRange` to Go `config.TroopConfig` / `StructureConfig`,
  `model.Troop` / `model.Structure`, balance YAML (troop vision ≥ mobility),
  and client `Troop`/`Structure` JSON models (run build_runner).
- Test balance loading and defaults.

### Task 2.2 — Visibility computation (TDD)
- Server `internal/game/visibility.go`:
  - `VisibilityState{Visible, Explored map[hex.Coord]bool}` per player persisted
    in `GameState`.
  - `RecalculateVisibility(gs)` computes union of `HexRange(vision)` around
    every troop and structure owned by each player; explored accumulates.
  - Player-owned structures with vision reveal terrain and entities; neutral
    structures revealed when in vision.
- Unit tests covering vision ranges, exploration memory, and loss of sight.

### Task 2.3 — Filter snapshots and deltas
- `GameState.FilteredForPlayer(playerID)`:
  - copy state for player, keep own troops/structures + entities on visible
    hexes, keep explored terrain, add `fog_enabled`, `visible_hexes`,
    `explored_hexes`; keeps both player summaries and contract scalars.
- Server engine recalculates visibility after map/start/move/attack/buy/turn
  start/structure combat/deserialize.
- Broadcast full filtered snapshots when an action changes what a player can
  see; filter delta broadcasts per player.
- Tests: hidden enemy absent from snapshot and delta; newly visible enemy
  appears; explored terrain memory persists; both clients see own units.

### Task 2.4 — Client fog rendering
- Add `fogEnabled`, `visibleHexes`, `exploredHexes` to client `GameState`.
- `HexMapComponent.updateFog` / `HexTileComponent`: visible tiles full color,
  explored-not-visible tiles dark overlay, unexplored tiles hidden/dark.
- Remove hidden enemy components; skip selection/pathfinding highlights on
  hidden hexes (own mobility ≤ vision keeps legal moves visible).
- Tests for fog JSON + filtering helper.

### Task 2.5 — Verify & PR #2
- `cd server && go test ./...`; `cd client && flutter analyze && flutter test`.
- Branch from `feat/unit-animations`, commit, push, open PR #2 with base
  `feat/unit-animations` (retargets to `main` after #1 merges).

## Milestone 3 — First-Run Interactive Tutorial

### Task 3.1 — Scripted tutorial scenario
- Local, no-server interactive map + engine state teaching:
  1. select a marine and move to highlighted hex;
  2. select marine and attack adjacent enemy dummy;
  3. select owned structure and purchase a troop.
- Pure-Dart `TutorialController` (steps, advance validation, restart) with tests.
- Prebuilt `GameState` matching server models and balance.

### Task 3.2 — Tutorial UI in existing game screen infrastructure
- `TutorialScreen` embedding `HexGame` with tutorial HUD/step card,
  highlights, and completion state; no WS dependency.
- Route `/tutorial`, Title "How to Play" wired to it.
- First-run prompt: `tutorialCompleted` persisted in `StorageService`;
  `SettingsProvider` exposes/sets it; title screen prompts new players
  (Start tutorial / Skip / Play).

### Task 3.3 — Tests, verify & PR #3
- Controller tests (valid step actions, wrong-tap rejection, completion).
- Storage/settings tests.
- Full verification, commit, push, open PR #3 base `feat/fog-of-war`.

## Completion criteria
- All three PRs are open/linked, each diff scope limited to its milestone.
- Server and client tests pass fresh at each milestone.
- `flutter analyze` exits 0.
