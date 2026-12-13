---
id: streamed-creature-spawn-plan
title: Per-chunk creature spawn plan for the streamed world
status: inprogress
priority: 18
complexity: 5
track: noita
depends: [world-streaming-biome-content, biome-creature-rosters]
blocked-by: []
areas: [creature-ai, entities, worldgen, streaming]
group: world-streaming-creatures
runner: claude
---

## Why
Creature spawns are planned once for a whole `CaveWorld`
(`generateCreatureSpawns` in `Sources/SimulationCore`), which a 16,384 ×
32,768-cell world that exists only chunk by chunk cannot use. The streamed
world needs the spawns of a chunk to be computable from the seed and the chunk
alone, so a chunk that is evicted and installed again gets the same spawns and
replay does not depend on visiting order. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- `Sources/SimulationCore` (next to `StreamedWorldGenerator`): a pure function
  from world seed and chunk position to that chunk's spawn list (kind, cell),
  integer-only and independent of any other chunk. Kinds come from the roster
  of the biome band the chunk lies in (`biome-creature-rosters`). A spawn cell
  is empty with standable ground in generated terrain, outside the guide
  corridor's start area, and no spawn lies within a stated safe distance of a
  `StreamedRun.Start` cell.
- A stated upper bound of spawns per chunk, sized so a full simulated region
  of creatures fits the tick budget; the bound is a named constant.
- Docs: `docs/interfaces/world-streaming.md` (a "Creatures" section for the
  spawn rule).
- Non-goals: creating, stepping or publishing creatures
  (`streamed-creature-simulation`), changes to Cave Run spawn planning or its
  digests, new creature kinds.

Assumption: spawn density per band follows the Cave Run roster weights scaled
to chunk area; the pass states the resulting average per chunk.

## Acceptance
- Tests: the same seed and chunk give the same list on repeated and
  out-of-order calls; different seeds differ; a chunk's list equals the list
  from a call made after its neighbors; every spawn cell is empty with ground
  below in the generated chunk; every kind belongs to the band's roster; no
  chunk exceeds the bound; a loop over every band finds at least one spawn in
  a stated sample of chunks.
- No spawn lies within the safe distance of the top start, `corridor:<depth>`
  or `gallery:<band>` start cells (test over every band).
- All existing goldens are unchanged (nothing calls the function in a run
  yet).
- Showcase scenario: exempt (pure function with no visible change); the
  Result says so.

## Result
`StreamedWorldGenerator.creatureSpawns(in:)` returns 0 to 2 spawns (kind, cell)
per chunk from the seed and chunk alone. No spawn lies within 48 cells (gap) of
any `StreamedRun.Start`. Nothing consumes it yet. Rule, bound and budget
arithmetic are in `docs/interfaces/world-streaming.md`, "Creatures".

Density per chunk, seed `0x5717EA3D00000001`, 4,096 chunks per band inside its
nominal depths (32,768 in total), target = band roster weight / 128:

| Band | Measured | Target | Ratio | Kinds never seen |
|---|---|---|---|---|
| 0 | 0.043 | 0.053 | 0.81 | slimeskimmer |
| 1 | 0.019 | 0.045 | 0.43 | crawler, emberwing |
| 2 | 0.026 | 0.035 | 0.73 | emberwing |
| 3 | 0.026 | 0.050 | 0.53 | slimeskimmer |
| 4 | 0.021 | 0.033 | 0.64 | crystalstalker |
| 5 | 0.020 | 0.039 | 0.52 | slimeskimmer |
| 6 | 0.004 | 0.027 | 0.15 | emberwing |
| 7 | 0.007 | 0.023 | 0.29 | crystalstalker |

Bands 1, 6 and 7 are below half their target: kinds that find no site take most
of their rolls (119 of 213, 81 of 99, 66 of 96), and there is no substitution.
Slimeskimmer (every band) and crystalstalker in band 7 cannot spawn on
generated terrain. The other absent kinds are only not seen in this sample.
Follow-up: `streamed-creature-habitat-gaps`.

Showcase scenario: exempt (pure function, nothing visible changes).

Unverified: timing and cost figures are estimates; nothing was launched; app
builds are left to the merge checks.
