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

## Result

A prototype that runs only in the tests compares what rock and wood do once they
are cut free: stay floating (today), crumble into sand, crumble with wood
turning to coal, or fall as one piece. Nothing in the game changes. The
recommendation is to crumble, with wood turning to coal, because its only new
simulation state is a list of search positions pending for the next tick
(snapshots, digests and saves must hold it), far less than falling as one piece
needs. Speed does not separate choices 2 to 4, but all three cost more than
keeping today's behaviour, which runs no search and adds nothing: at cap 256,
p95, 0.58 to 0.68 ms on the blast step with 1 worker, and 2.6 to 3.2 ms in the
quiet cave with 1, 2 or 4 workers, mostly the prototype's stand-in for
collecting removed cells. Any choice that brings pieces down also brings down
terrain that already floats, but only at the first dig or blast that removes one
of its cells (acid, burn-out and melting count too), and the world's own
activity removes cells without the player digging.

Comparison page: `docs/comparisons/detached-terrain-spike/index.html`.

Limits used by the prototype and recommended for shipping: `maximumPieceCells`
256 and `maximumVisitedCellsPerTick` 2048. Leftover rule: a search cut off by the
tick's budget is dropped without a verdict, and its seed and all later seeds are
searched first on the next tick, in order. The budget is always larger than the
piece cap. The choice of numbers is not firm. The same sweep on a loaded Mac gave
256 and 2048 by the rule in 3 of 6 runs, 4096 and 8192 in 2, and 1024 and 4096 in
1 (the run behind the page). In 2 of the 3 runs that gave 256 no cap passed and
256 was only the fallback, and cap 256 itself went over 1.0 ms in 3 of 6 runs
(1.167, 1.262 and 1.289 ms). The smaller pair is the cautious choice. In the run
behind the page it cost 0.680 ms added (p95, blast step, one worker) and 0.264 ms
for the search alone, both within the 1.0 ms bound. That added time is not the
total cost: it comes from a tiny hand-built world, without collecting removed
cells in a full cave. In the quiet cave the added p95 is 2.557 to 3.216 ms, mostly
the prototype's stand-in for that collection, which the rule does not cover.

A piece over 256 cells, such as a large overhang or a section of wall, counts as
attached and does not fall under any choice. Freshly generated worlds of the five
daily seeds already hold such floating pieces: 24 to 34 per cave world (49549 to
110512 cells) and 34 to 49 per 2048x2048 square of a streamed world (51336 to
105611 cells; one square per seed, where pieces touching its edge count as
attached). They stay in the air unless cutting breaks them into parts of at most
256 cells.

No showcase scenario: no shipped behaviour changed.

Implementation goals by choice:

- Choice 1, stay floating: none.
- Choice 2, crumble into sand: one goal. Workers record removed cells, merged in
  rank order, and one serial search pass with a new `TickPass` case runs before
  rigid bodies; the pending search positions become new state in snapshots,
  digests and saves. An optional second goal adds a rubble material (`Material`,
  its catalogue row, movement, colours, sounds, save and digest versions).
- Choice 3, crumble with wood turning to coal: the same goal as choice 2, with
  wood becoming coal, and the same optional rubble goal.
- Choice 4, fall as one piece: the search pass of choice 2, its saved pending
  list included; then the falling piece itself (cell payload, mask collision,
  snapshot and digest fields, saving so terrain in flight does not vanish on load,
  drawing); then blasting and digging it in flight and its contact with the player
  and creatures. Damage from falling pieces could follow, reusing the contact rule
  of `rigid-body-impact-damage`. It keeps limits of its own: no rotation, and one
  cell under an edge stops the whole piece.

Not verified: iPhone performance; timings on a quiet machine (every run was
under load). The times are indicative only: the timing run behind the page was
taken on a loaded machine, and the two halves of its baseline differ by more
than 20% in 4 of 6 rows, so the run itself says to measure again. Also not
verified: video playback in a desktop or phone browser (single frames were
checked in headless Microsoft Edge); the cost of recording removed cells in the
workers and of what choice 4 would add; how any option plays. Two things seen in
the scenes were not traced: debris cells left hanging after the ledge crumbles,
and the boulder pool still changing when the run ends.

In choices 2 and 3, loose metal, glass and pitch also become sand; the
implementation goal can set this per material.

What should terrain do when it is cut free: 1. stay floating, as today; 2.
crumble into sand, wood included; 3. crumble into sand, with wood turning to coal
(recommended); or 4. fall as one piece?
