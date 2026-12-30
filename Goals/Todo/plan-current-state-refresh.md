---
id: plan-current-state-refresh
title: Bring PLAN.md's state and gap table up to date
status: todo
priority: 30
complexity: 4
epic: tooling
depends: [noita-view-width]
blocked-by: []
areas: [docs, docs-interfaces]
runner: claude
refinement-costs: 5.08
refinement-costs-architect: 2.10
refinement-costs-manager: 2.98
---

## Why

Planning and refinement passes read `PLAN.md` to decide what the game lacks, pillar
by pillar. Its "Current state" and "Gap analysis toward Noita-like play" sections
describe an old game: seventeen materials (there are 30), ten instant ray-cast
spells (the recipe registry is larger and projectiles are entities), and a gap
table that lists delivered goals as missing. That leads to duplicate or wrong
goals.

## Scope

Rewrite two `PLAN.md` sections from the code and `Goals/`, as a present-tense
blueprint: "Current state" (its heading becomes `## Current state`) and "Gap
analysis toward Noita-like play" with its subsections.

- "Current state" names the modes the title screen offers (Streamed Run included),
  the materials and their reactions, spells and wands, creatures, the boss, perks,
  the sanctuary, saves, rendering and the verification tools, each as the code has
  it. No verification history, test narratives, seeds, coordinates or "not
  verified" notes, in either section.
- Gap table: keep the seven rows and three columns. At most about five gaps per
  row, naming the parent goal where a goal group exists. Every goal id named
  anywhere in the two sections (table and prose) is open. A gap with no goal says
  "no goal".
- "Decisions for the streamed run in the app" holds decisions: correct false
  statements in place; do not move, shorten or re-decide them.
- Delete the closing paragraph "Infrastructure goals that unblock parallel work
  come first" (its goals are all merged). Reword "Keep the table current when
  goals land": the goal that closes or opens a gap edits its own row, and a
  planning pass checks each id's folder before relying on it.
- Keep the pillar names and numbers, the headings "The overworld" and "World
  scale: Noita versus Noirpx", and the run persistence item: goal files cite
  them.
- The World scale figures and the view width figures come from
  `noita-view-width`, which lands first. Name the constant behind a figure where
  one exists.

In `docs/interfaces/host-and-input.md`, rename "Chunk priority bands (not wired)"
to "Chunk priority bands" and describe the code:

- `StreamedRunCamera.residency(focus:)` calls `ViewportTracker` once per run step
  with a square viewport of `StreamedRun.viewEdgeCells` on the run's focus.
- Bands decide only which chunks are installed or evicted, never which are
  simulated (limits and per-tick install budget: `StreamedWorld.swift`).
- Which chunks are simulated differs per path; state each one from its code:
  Streamed Run, streamed sandbox scenario, Cave Run in the app (the whole level is
  resident, but only the active chunks around the view are simulated) and Cave Run
  scenario (every chunk).
- Restate "Wiring constraints" as current behavior, link `world-streaming.md` for
  install order, and check the Distance, Approach and Heading bullets against
  `ViewportTracker.swift`.

Also: `docs/interfaces/liquid-flow-velocity.md` cites `PLAN.md` by line number.
Cite heading names instead.

Non-goals: performance measurements, architecture sections, milestones, Beacon Run
passages outside the two sections (`beacon-run-removal` owns them; the hostile
caves row, including its Beacon Run enemy, is part of this rewrite), a test or
guard that parses `PLAN.md` (goal files move at delivery, so it would break
merges), code.

## Starting points

Checked when the goal was refined; confirm against code and goal folders when
implementing.

| Row | Read | Open goals that may fill the Missing column |
|---|---|---|
| Living material world | `Material.swift`, `ReactiveBehavior.swift` | `material-reaction-graph`, `rigid-body-buoyancy`, `material-electricity`, `gas-liquid-phase-change`, `material-roster-breadth` |
| Spellcraft | `RecipeRegistry.swift`, `ProjectileEntity.swift`, wand code | `spell-system`, `touch-wand-casting`, `spell-glyph-pickups`, `homing-shots-steer`, `skip-bolt-spell` |
| Hostile caves | `CreatureSpecies.swift`, `BossEncounter.swift`, `Pathfinder.swift` | `creature-bodies`, `creature-flight`, `creature-spell-casters`, `creature-spawner-nests`, `streamed-creature-pathing` |
| Descent | `StreamedRun.swift`, `StreamedSanctuary.swift`, `CaveRun.swift` | `streamed-sanctuary-shop`, `streamed-sanctuary-perks`, `streamed-run-suspend-save`, `streamed-run-boss`, `world-surface-opening`; gold has nowhere to be spent |
| Survival kit | `DamageType.swift`, `CreatureStatus.swift` | `streamed-run-player-statuses`, `streamed-run-flask`, `player-breath-and-drowning`, `material-ingestion-effects`, `player-kick` |
| Presentation | renderer passes, `FixtureViewport.swift` | `streamed-run-sound-effects`, `streamed-run-music-and-beds`, `world-sky-parallax-stack`, `draw-rigid-bodies` |
| Scale and performance | `StreamedWorld.swift`, `SimulationWorker.swift` | `sim-allocation-free-tick`, `snapshot-incremental-large-world-gate`, `renderer-atlas-effective-incremental`, `render-frame-rate-harness` |

## Acceptance

- [ ] Neither section contains a version number or a date, except inside a goal
      id.
- [ ] The material count and names match `Material.allCases`.
- [ ] Every backticked goal id in both sections resolves to a file under `Goals/`
      outside `Merged/` and `Dropped/`; the report lists each id and its folder.
- [ ] Each statement that something is missing or present was checked against
      code; the report lists the file checked for each gap table row.
- [ ] Each number under "World scale" is checked against a named constant or
      shown to follow from one; the report lists them.
- [ ] The table has seven rows and three columns, and the seven pillar names and
      the two subheadings are unchanged.
- [ ] The only headings that change are the "Current state" heading and "Chunk
      priority bands" in `host-and-input.md`.
- [ ] The infrastructure paragraph is gone.
- [ ] `host-and-input.md` no longer says that no host code calls
      `ViewportTracker`, and its statement of installed and simulated chunks
      matches the code for each of the four paths.
- [ ] `liquid-flow-velocity.md` cites no `PLAN.md` line numbers.

## Result

Written at delivery.
