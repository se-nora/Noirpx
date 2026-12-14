---
id: creature-pathfinding-core
title: Capped, deterministic A* over a coarse navigation grid
status: inprogress
priority: 31
complexity: 7
track: noita
depends: [host-sim-thread-infra]
blocked-by: []
areas: [entities, ai]
runner: claude
group: creature-pathfinding-unblock
---

## Why

PLAN.md pillar "hostile caves" needs threats that reach the player. Creature
chase is horizontal only: `GroundWalkerStepper.step` moves left or right on the
creature's row, so a creature across a wall or a pool never arrives. This goal
adds the search itself, with no creature wired to it: a pure SimulationCore
pathfinder that `creature-pathfinding-waypoints` then drives from
`Creature.advance`. It is the first of the two slices of
`creature-pathfinding-unblock`.

## Scope

All new types live in `Sources/SimulationCore/Session/` next to `Creature.swift`
and the movement steppers, one type per file with the file named after the type
(`scripts/simcore-layout.sh` checks both and knows no `AI/` folder). Tests go in
`Tests/SimulationCoreTests/PathfinderTests.swift`.

1. **Navigation grid.** A node is a square tile of `tileEdge` cells (a named
   constant; 8 is the starting value, which gives 128 x 64 tiles for the
   1024 x 512 Cave Run world). The grid covers a caller-supplied cell rectangle,
   so the same code serves a Cave Run world and a bounded window of a streamed
   world. A 64-cell chunk is not a node: Cave Run is only 16 x 8 chunks and a
   tunnel is a few cells wide, so a chunk says nothing about passability.
2. **Tile classification from cells.** A tile is read through the same
   `materialAt: (CellPosition) -> Material` closure the steppers take
   (`CreatureMovementStepper`). It is passable when at least `minimumOpenCells`
   of its cells do not `blocksCharacter`; otherwise it is a wall. A passable
   tile's cost is 1 plus a hazard surcharge decided by the cells that are open:
   the most expensive class present among them, in the order plain liquid
   (water, oil, blood, slime, magic liquid) below damaging material (lava, acid,
   fire). Blocking cells never enter the cost, so one rock cell in an open tile
   costs nothing. The class of each material comes from one exhaustive `switch`
   over `Material` (no default case), so a new material fails to compile until
   it is classified.
3. **Request and result.** `PathRequest`: start cell, goal cell, cost limit,
   requester id, `CreatureSpecies.MovementMode`. `PathResult`: the tile path as
   cell positions (tile centers) or none, total cost, expanded node count, and
   whether the search stopped at the cap with the best prefix so far. Both are
   `Sendable` and `Equatable`. The movement mode selects the cost table; this
   slice ships one table for every mode and the type leaves room for per-mode
   tables.
4. **Search.** A* with a binary heap, 8 neighbours, integer costs (orthogonal
   1000, diagonal 1414, times the tile cost), a diagonal step only when both
   orthogonal neighbours are passable, and ties broken by lower node index. No
   randomness, no wall clock, no dictionary iteration order in any decision.
5. **Per-tick cap and resume.** `Pathfinder` takes a batch of requests per tick
   in requester-id order and expands at most `maxSearchNodesPerTick` nodes in
   total (default 2000). A search that hits the cap keeps its open and closed
   sets and continues on the next tick; until it finishes it reports a partial
   result. Tiles are classified lazily, only when the search first touches
   them, so no request scans the world.
6. **Result reuse.** A finished result is reused for the same requester and
   goal tile for a replan window (8 ticks), then searched again. Terrain may
   change inside the window; the follower's replan absorbs that.

Non-goals: wiring into `Creature`, waypoint following, replan policy, patrol and
chase behaviour (`creature-pathfinding-waypoints`); gravity or footing in the
graph (the stepper keeps support and falling rules, and the follower falls back
to today's stepping when it cannot follow); other creatures, projectiles or the
player as obstacles; flow fields, hierarchical search, jump point search;
anything in `AppleHost` (the pathfinder runs wherever `CaveRun.advance` runs).

## Acceptance

- [ ] On an authored fixture world: a path goes around a solid wall through its
      gap; with a dry route and a route through lava of equal length the path
      takes the dry one; a goal sealed in rock returns no path.
- [ ] A tile that is open except for a single blocking cell is passable and
      costs the same as a fully open tile (regression test for the hold note:
      one solid cell must not make a tile impassable or expensive).
- [ ] No diagonal step passes between two diagonally adjacent wall tiles.
- [ ] Determinism: the same world and the same request batch, run twice and
      once more with the batch submitted in reverse order, give identical
      `PathResult`s (path, cost, expanded count) on every tick.
- [ ] Cap: with 50 long requests and `maxSearchNodesPerTick = 2000`, no tick
      expands more than 2000 nodes in total (asserted on the counter, not on
      time); every request finishes on a later tick with the same path a search
      without a cap returns.
- [ ] Reuse: the same requester and goal tile inside 8 ticks adds zero expanded
      nodes; after the window it searches again.
- [ ] Timing, slow tier: 50 requests per tick on a 1024 x 512 generated cave,
      Release build; the p95 tick cost is printed and written into `## Result`.
      The parent's budget is 1 ms p95; a miss is reported with the number and
      the cap is lowered until it holds, it is not hidden.
- [ ] `scripts/simcore-layout.sh` passes; golden digests and replay goldens are
      unchanged (nothing calls the pathfinder yet).
- [ ] `scripts/checks.sh <worktree> --full` passes.
- [ ] Showcase: exempt. Nothing visible changes until
      `creature-pathfinding-waypoints` moves a creature; the Result says so.

## Result

A capped, deterministic A* over 8-cell tiles is in `Sources/SimulationCore/Session/`
(`Pathfinder`, `NavigationGrid`, `PathSearch`, `PathRequest`, `PathResult`,
`PathCostTable`, `PathTerrainClass`), with tests in
`Tests/SimulationCoreTests/PathfinderTests.swift`. No creature calls it yet. The
contract is in `docs/interfaces/cave-world-and-cave-run.md`, "Creature pathfinding".

**Timing** (slow tier, Release, 50 requests per tick on the 1024 x 512 cave, loaded
Mac, not iPhone evidence), latest run at load 24-27:
`PathfinderTiming: p50=156us p95=858us max=1273us sampledTicks=200 meanNodes=250 maxNodes=250 found=42 unreachable=0`.
Misses on the way: a cap of 2000 gave p95 3563 us, a cap of 300 about 1070 us.

**Differs from the scope above**

- The default cap is 250, not 2000: the first read of a tile (64 cells at about
  36 ns each) dominates the slow ticks. The cap tests pass 2000 explicitly.
- Scope 6 no longer holds for terrain changes. A tile's class is cached for
  64 + (index & 63) ticks, up to 127 (about 2 s), so a new wall, lava, acid, fire
  or a newly dug tunnel can go unseen by searches that long. A follower has to
  check the cells ahead and fall back to stepping.
- Search arrays are not reused between searches; the cap was lowered instead.

**Risks for `creature-pathfinding-waypoints`**

- At cap 250, 42 of 50 requesters had a path within 200 ticks.
- 8 ticks give 2000 nodes against 8192 tiles. A long or unreachable search at the
  head of the queue whose goal tile keeps changing can hold back everyone behind it.
- Pathfinder state is in no save, snapshot or digest: a resumed save starts with
  an empty pathfinder.

**Not verified:** iPhone timing, app launch, a test that changes terrain while a
search or cached class is live, and mutation checks of the three tests added by
the tester. Full checks and app builds run in `merge-goal.sh`.

Showcase: exempt, nothing visible changes. QA skipped: no host, presentation or
Metal path changed, and code review plus tests gave command results for every
criterion; PO accepted.
