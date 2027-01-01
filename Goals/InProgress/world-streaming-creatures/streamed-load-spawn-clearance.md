---
id: streamed-load-spawn-clearance
title: Keep creatures clear of the player when a streamed run is loaded
status: inprogress
priority: 38
complexity: 3
epic: creatures
depends: [streamed-run-save-slots, streamed-creature-simulation]
blocked-by: []
areas: [streaming, entities]
group: world-streaming-creatures
runner: claude
refinement-costs: 5.24
refinement-costs-architect: 2.06
refinement-costs-manager: 3.18
---

## Why

A loaded streamed run rebuilds its creatures from the spawn plan, so one can
appear touching the player and hit them on the first ticks after Continue, and
saving and loading again can repeat it. Saving creature position and health is
not wanted (the world may become inconsistent); keeping rebuilt spawns out of a
radius around the player is enough. Serves PLAN.md pillar 3 (Hostile caves).

## Scope

- Rule: in the first population pass of a restored run, a planned spawn is
  rebuilt only if its body is more than `creatureSafeDistance` (50) empty cells
  from the player's body (`StartExclusion.gap(spawnBody, playerBody) > 50`,
  body to body, so it holds for any player size).
- That first pass is the only one that needs it: a decoded save has the whole
  region around the focus resident, so later passes populate only chunks far
  from the player.
- A skipped spawn is skipped, not deferred: its chunk is still marked
  populated, it takes no creature id or territory place and is not recorded as
  killed, and it returns when the chunk has left the simulated region and
  re-entered. Until then the creature and its gold are absent (estimated at
  0.1 to 0.3 creatures per load).
- `StreamedRun(restoring:)` sets a one-shot flag on `StreamedCreatures`
  (`Session/StreamedRun.swift`, `Session/StreamedCreatures.swift`), cleared
  after the first population pass. Fresh runs never set it. The flag stays out
  of the creature digest, with the reason noted in the code. No save format
  change, so existing saves get the clearance too.
- `docs/interfaces/world-streaming.md` "Restore" and "Known limits" say what a
  load does, including that the no-damage promise is for a player who stands
  still.
- Non-goals: saving creature position or health; the killed-spawn record
  (`streamed-killed-record-save`); deferring skipped spawns; a grace period for
  a player who walks toward creatures; applying the rule to fresh runs or later
  population passes (`streamed-creature-offscreen-population` owns population
  radius).

## Acceptance

- A `SimulationCore` test saves and loads through `StreamedRunCodec` with the
  player standing beside a planned spawn (gap 0 or 1, not overlapping it: an
  overlapping spawn is already refused today). After the first tick no planned
  spawn within 50 empty cells of the player's body is listed. The test fails on
  `main`.
- Boundary: a planned spawn at gap 50 is skipped and one at gap 51 is rebuilt;
  spawns farther out match the plan.
- In a loaded run a player who stands still takes no contact, creature-shot or
  creature-blast damage in the first 60 ticks. Terrain damage does not count.
  Creatures may walk into the radius during those ticks.
- A skipped spawn is not recorded as killed and returns once its chunk has left
  the simulated region and re-entered.
- A fresh run's spawn plan, creature digests and scenario fingerprints are
  unchanged.
- Showcase scenario: exempt, since scenarios only build fresh runs; the Result
  says so.

## Result

- A loaded streamed run does not put a creature beside the player. The first step after a load rebuilds only planned creatures whose body is more than 50 empty cells from the player's. Without this rule, a player who saves beside a spawn can be bitten in the first second after Continue without moving.
- **Existing streamed saves stop loading** (save format 11 to 12). The change comes from the killed record delivered with this goal (`streamed-killed-record-save`); the clearance rule itself needs no format change.
- A creature left out is not dead and its gold is not lost. It returns when its chunk leaves the simulated region and comes back.
- A player who stands still takes no creature damage in the first 60 ticks after a load. This is tested beside one melee creature. Creatures farther away may walk up to the player, and the player may walk to them.
- New runs, creature digests and scenario fingerprints are unchanged.
- No showcase scenario is added: scenarios build only fresh runs, and none saves and loads one.
- Unverified:
  - The cleared area is not observed on screen; the evidence is tests.
  - The 60-tick result is not tested for other creature kinds. A chargeshade starting 51 cells away could in theory reach the player in that time, which is judged unrealistic.
  - That one pass is enough at the world's edge is argued from the code, not tested.
  - Nothing was run on a physical iPhone.
