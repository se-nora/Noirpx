---
id: creature-pathfinding-waypoints
title: Creature waypoint following and path replan integration
status: inprogress
priority: 31
complexity: 7
track: noita
depends: [creature-pathfinding-core, creature-species-framework]
blocked-by: []
areas: [entities, ai]
runner: claude, opencode
group: creature-pathfinding-unblock
---

## Why

A pathfinder alone doesn't move creatures. This second slice integrates the pathfinder with `Creature.advance()` so ground walkers (and hoppers/flyers via deferred stepper modes) follow waypoints, replan every N ticks, and chase the player through tunnels around liquids avoiding solid terrain. This unblocks `territory-component`, `territorial-patrol`, `territorial-aggro`, `creature-boss-encounters`, and `creature-factions-and-packs`.

## Scope

### In this slice

1. **`WaypointPath`** — `[CellPosition]` list of chunk-aligned waypoints (lower-left cell of each chunk along path), plus `currentIndex: Int`, `replanEveryTicks: Int`, `lastPathRequestTick: Int`. Stored per creature as optional session state (not in snapshot digest).

2. **Creature path integration** — `Creature` gains:
   - `var currentPath: WaypointPath?` (session-only, excluded from `Equatable`/`Digest`)
   - `func requestPath(to goal: CellPosition, worldTick: Int, materialAt: ...) -> Bool` — submits `PathRequest` to pathfinder; returns true if path started.
   - `func advanceAlongPath(materialAt: ..., bounds: ...) -> CellPosition?` — returns next cell toward current waypoint, or nil if path complete/failed. Uses existing `CreatureMovementStepper.step()` for per-cell movement (support, death rules preserved).

3. **Replan cadence** — default `replanEveryTicks = 8`. Creature advances along current path until reaching goal or `lastPathRequestTick + replanEveryTicks <= worldTick`, then requests new path. If player moves while chasing, replan early (distance threshold: > 2 chunks from last target).

4. **State machine integration** — `updateState()` in `Creature.advance()`:
   - `.chase`: if player within `detectionRadius`, request path to player position; advance along waypoints using stepper.
   - `.wander`/`idle`: if creature has territory waypoints (future `territory-component`), patrol between them using same path follower.
   - Path not found within `maxCost` → fall back to existing horizontal `GroundWalkerStepper.step()` behavior (no regression).
   - Path goal reached → state transitions to `.idle` or `.attack` (if contact).

5. **Chase behavior** — creature chases player through tunnels, around liquids, avoids solid. Path computed against `materialForGameplay(at:)` snapshot (read-only, never mutates terrain).

6. **Tests** — `Tests/SimulationCoreTests/CreaturePathfindingTests.swift`:
   - ChimeWarden patrols between two waypoints using pathfinder (deterministic waypoint sequence).
   - Creature chases player through tunnel around liquid, avoids solid wall.
   - Replan cadence: path refreshed every 8 ticks when player moves.
   - Fallback to horizontal stepper when path not found.
   - No path request mutation of world snapshot.
   - Deterministic: same seed + inputs = identical creature positions across ticks.

### Out of scope

- Territory waypoint generation (see `territory-component`).
- Aggro radius logic (see `territorial-aggro`).
- Infighting (see `creature-factions-and-packs`).
- Dynamic obstacle avoidance within a path (replan handles changes).
- Swimmer/flyer/climber movement modes (see `creature-mobility-*` goals).

## Acceptance

- [ ] `WaypointPath` type exists, `Sendable`, `Equatable`; stored per creature as session-only state.
- [ ] `Creature` has `requestPath(to:worldTick:materialAt:)` and `advanceAlongPath(materialAt:bounds:)`.
- [ ] ChimeWarden patrols between waypoints using pathfinder (observable: creature position sequence matches waypoints).
- [ ] Creature chases player through tunnel with liquid detour around solid wall (fixed seed, bounded tick count).
- [ ] Replan every 8 ticks default; early replan when player > 2 chunks from last target.
- [ ] Fallback to existing stepper when pathfinder returns no path (no behavior regression).
- [ ] Pathfinding reads published snapshot; never mutates terrain.
- [ ] Deterministic replay: same seed + inputs = identical creature positions (session digest stable).
- [ ] `swift test --parallel -c release` passes for new tests.
- [ ] Xcode macOS Debug build succeeds.

## Evidence Required

- Diff showing: updated `Creature.swift` (path state, requestPath, advanceAlongPath, state machine changes), new `Sources/SimulationCore/AI/WaypointPath.swift`.
- Test output: `swift test --parallel -c release` passes, default tier ≤ 22s, no test > 3s.
- Replay test: session digest identical across runs with same seed.

## Risks

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Path cache returns stale path after world dig | Medium | Medium | Cache key includes worldTick; digging changes snapshot tick → cache miss → replan. |
| Chunk-aligned waypoint inside solid cell | Medium | Medium | Waypoint follower calls stepper's `canStand` before moving; if unsupported, stays put and requests replan. |
| Replan every tick causes performance spike | Low | Medium | `replanEveryTicks=8` default; cap 50 pathfinds/tick enforced in core pathfinder. |
| Diagonal path step through corner where both orthogonals are solid | Medium | High | Core pathfinder prevents corner-cutting; unit test locks this. |

## Blocked Items

None. Depends on `creature-pathfinding-core` (this pass) and `creature-roster-breadth` (roster entries define spawn placement for path targets). `host-sim-thread-infra` already merged.

## Inherited from creature-pathfinding-core

The text above predates the delivered core; where they differ, this holds. Correct it before dispatch.

- Waypoints are 8-cell tile centers, not chunk corners. The sources are in `Sources/SimulationCore/Session/`; there is no `AI/` folder.
- The core caps nodes per tick (default 250), not pathfinds per tick. It reuses a finished result for 8 ticks per requester and goal tile.
- Tile classes are cached for up to 127 ticks and the cache key holds no world tick, so a follower checks the cells ahead for new walls and hazards and falls back to stepping.
- Keep a goal tile fixed at least as long as its search, or bound one requester's share of the budget; otherwise one long search can starve the queue.
- Decide whether creatures follow partial (`searching`) paths, and how a resumed save stays deterministic with an empty pathfinder.
- A cheaper first read of a tile (per tile or chunk, or invalidation from changed chunks) would let the cap rise and the cache lifetime drop. Measure with `PathfinderTests/testSlowTierTimingOnGeneratedCave`.
- First visible change of the pair: it needs a showcase scenario.

## Result

Ground-walking, non-turret creatures that are chasing in Cave Run now follow
pathfinder waypoints: down steps, through water and under walls, with a
one-cell step hop. Without a usable path they fall back to the old horizontal
chase. Showcase: `creature-underpass-chase` (a chase, not a patrol). PO
accepted; QA accepted with limits.

What differs from the text above:

- Patrol: the follower runs only in `.chase`, and `requestPath` clears path
  state in every other state. The patrol test uses hand-written paths, forces
  `.chase` and never runs the pathfinder; the game has no patrol behaviour.
  `territorial-patrol` has to add a state that keeps a path outside `.chase`.
- "Unblocking" covers the follower geometry and the run-owned pathfinder only,
  not patrol, aggro or packs.
- The chase-through-tunnel criterion is met in a narrowed form: water, one-cell
  steps and a hand-aligned layout. Ground walkers cannot change height
  otherwise.
- Save rules version 26 -> 27 (layout unchanged). Old Beacon Run and Cave Run
  v2/v7 saves are rejected; legacy v3 still loads; streamed saves are
  unaffected.
- Path state is not saved. A restored run matches a control run that called
  `resetCreaturePathing()` at the save tick, but can differ from an
  uninterrupted run once a creature is chasing.
- Decode and restore now reject duplicate creature ids and ids not below
  `nextCreatureId`. A crafted save with `nextCreatureId` near `UInt64.max`
  still passes and can wrap into a repeated id
  (`save-creature-id-allocator-overflow`).
- Hops move up to the creature's width in one tick (velocity (+-k, +-1)).
- `testPathingOffReproducesPreChangeGolden` cannot tell pathing on from off:
  golden `0xcc3b522d23dbfc2e` passes both ways, because no ground follower
  chases in that script. Chase coverage comes from the other chase tests and
  the showcase test.
- The 22s default-tier budget is stale (measured at 441 tests, now about 3300).
  The 26 new tests take 4.20s in total, the slowest 1.74s; the unit step took
  124s on 8 jobs.

Known limits, not built or tested:

- A path on the same tile row that first leads away around an obstacle the
  walker cannot climb might still pace back and forth.
- In generated caves it is unmeasured how often paths engage. A tunnel that
  straddles two tile rows, or a climb above one cell, silently falls back to
  the old chase (`creature-pathing-generated-caves`).
- Chasing a moving player is untested even on flat ground; the held goal can
  lag by up to 8 ticks or 16 cells.

Unverified: the showcase MP4 was not watched (stills from an earlier commit
were), the running app, per-tick search cost and memory, and iPhone
performance (no device evidence). App builds are checked by the delivery gate
only.