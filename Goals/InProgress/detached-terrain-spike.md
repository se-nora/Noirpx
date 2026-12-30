---
id: detached-terrain-spike
title: Spike what terrain does when it is cut free
status: inprogress
priority: 40
complexity: 8
epic: materials
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [benchmarks]
runner: claude
refinement-costs: 3.31
refinement-costs-architect: 1.43
refinement-costs-manager: 1.88
---

## Why

PLAN.md pillar 1 (living material world). Rock or wood cut loose by a blast,
removed cells or burning stays hanging in the air. Free-floating rock is removed
only while a Cave Run world is generated (`CavernGenerator.removeSmallRock`,
pieces under 48 cells); nothing does it during play, and no open goal changes
that. The cave-in of `world-dynamic-events` is a scheduled event, not a
consequence of what the player cut.

What it costs to find a loose piece in a chunked fixed-tick world is unknown, and
what the piece should then do is a choice for the project owner.

## Scope

A prototype in the `SandboxScenariosTests` target only
(`Tests/SandboxScenariosTests/DetachedTerrainSpike*.swift`), run by one
documented Release `swift test` command gated by
`NOIRPX_DETACHED_TERRAIN_SPIKE=<absolute output directory>`. Do not gate it with
`NOIRPX_BENCHMARK`, which `scripts/checks.sh --full` sets; list the skip in
`Tests/skip-list.tsv`. Default-tier spike tests use small grids.

It compares:

1. **Stays floating**, today's behaviour and the timing baseline.
2. **Crumbles into loose powder.** Sand serves for rock; wood turning to sand
   will look wrong, so show wood with one other existing powder too (ash or
   coal). Add no material: the page lists what a rubble material would touch
   (`Material`, catalogue row, movement, colours, sounds, save and digest
   versions).
3. **Falls as one piece**, keeping shape and materials: origin, vertical speed
   and a cell mask with a material per cell; one-cell sub-steps with cell-exact
   collision and no rotation; stamped back on landing, and only into the picture
   while falling.

The prototype works from outside `Simulation.advance`: after each tick it
compares the changed chunks with the previous snapshot, lists the removed static
cells sorted by (y, x), runs one serial search, and applies the result as
material commands for the next tick (`@testable` access if commands cannot write
what is needed). No hook in the tick.

Search rules:

- Seeds are the static 4-neighbours of every cell that was static and no longer
  is, whatever removed it: blast, `.empty` command, acid, burn-out, melting.
  The last three happen in the phased material pass and never go through `set()`,
  so there is no single list of removed cells to read.
- Indestructible cells never come free. A piece is attached if it reaches an
  indestructible cell, the world edge, a chunk that is not resident or not
  active, or if it exceeds the cap. Resting on powder or liquid does not attach
  it.
- A search that meets a cell already judged attached is attached.
- Name `maximumPieceCells` (try 256, 1024 and 4096),
  `maximumVisitedCellsPerTick`, and what happens to seeds left when that budget
  runs out, and justify them by measurements.
- State the known gap: powder flowing out from under a piece removes no static
  cell, so it starts no search.

Scenes are hand-authored (a ledge blasted off, a boulder dug free by scripted
`.empty` commands, a wooden beam cut through) and stay out of `SandboxCatalog`.
`FixturePixels` draws the frames; videos are encoded with ffmpeg as
`Sources/CaptureComparison/ScenarioRender.swift` does. `draw-rigid-bodies` is
not needed.

The page also states what shipping would need and the prototype skips: workers
recording removed cells merged in rank order, one serial pass with a new
`TickPass` case before rigid bodies, and for option 3 the cell payload, mask
collision, snapshot and digest fields, saving (terrain in flight would vanish on
load), drawing, being blasted or dug while falling, and contact with the player
and creatures.

Out of scope: shipping any option, save format changes, new materials, rotation,
damage from falling pieces (the implementation goal after option 3 can reuse the
contact rule of `rigid-body-impact-damage`), drawing box bodies, collapse from
weight or stress, a showcase scenario (the app does not change; say so in
`## Result`).

## Acceptance

- The documented command writes one video per option for each of the three
  scenes, with the same inputs and tick count.
- Each option gives the same per-tick digest and piece state on two runs and with
  1, 2 and 4 workers.
- Tests cover: a piece across a chunk border; negative coordinates if the
  authored world allows them; a piece touching a non-resident chunk (through a
  residency-gated simulation, since Cave Run has no residency); a piece exactly
  at the cap (detached) and one cell above it (attached); the visited budget
  running out.
- One test per cause (blast, `.empty` command, acid, burn-out, melting) shows it
  seeds the search.
- Options 2 and 3 account for every cell: static cells before equal cells
  converted, in flight or stamped back. A cell that cannot be stamped back is
  counted and reported.
- The page shows added time per tick, p50 and p95, for a quiet scene (idle cave,
  no removals) and a worst case (a rock blast at the 512-cell cap that leaves many
  loose fragments, plus one search that runs to the piece cap), at 1, 2 and 4
  workers beside the unchanged baseline, in interleaved rounds after warm-up.
  Removed-cell collection, search and each option's own work are separate. It
  names the machine and says iPhone was not measured.
- The page names the chosen `maximumPieceCells`, `maximumVisitedCellsPerTick`
  and leftover-seed rule with the measurements behind them.
- The page reports, for the five `DailyWorld.seeds`, how many pieces at or below
  the chosen cap already float at the start: what the first nearby dig would
  bring down.
- No diff in `Sources/`, `AppleHost/`, `Package.swift` or
  `Tests/ScenarioFingerprints/`; each default-tier spike test takes under 3 s in
  Release.
- `docs/comparisons/detached-terrain-spike/index.html` with `overview*.png`
  follows the spike page rules in `AGENTS.md`, gives a recommendation and stays
  under 5 MB; `~/.config/opencode/skills/noirpx-loop-v2/scripts/render-page.sh`
  prints `PAGE OK` for it.
- `## Result` names the page's path, lists the implementation goals each option
  would need, and ends with the owner question and its numbered choices as its
  own last paragraph, one choice keeping today's behaviour.
