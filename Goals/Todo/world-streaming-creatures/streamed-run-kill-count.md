---
id: streamed-run-kill-count
title: Count kills in the streamed run
status: todo
priority: 38
complexity: 4
epic: creatures
depends: [streamed-run-gold, streamed-killed-record-save]
blocked-by: []
areas: [sim-rules, persistence-core, streaming, app-host]
group: world-streaming-creatures
runner: claude
refinement-costs: 1.93
refinement-costs-architect: 0.69
refinement-costs-manager: 0.98
refinement-costs-po: 0.26
---

## Why
A streamed run pays gold for a kill but does not count it, so its death summary
always reads `Kills 0` (the streamed builder in
`AppleHost/SnapshotPublisher.swift` hardcodes it). Serves PLAN.md pillar 3
(Hostile caves).

## Scope
- Add `StreamedRun.runKills`, increased in `StreamedRun.advance` beside
  `gold.spawnDrops`, from the same `creaturePopulation.stepDeaths` (each death is
  reported on one tick only).
- Cave Run's rule: every creature death counts whoever caused it, including split
  children, except death of old age (`Creature.reachedLifetime`). Share the
  filter with `CaveRun` if that stays simple.
- A restore must not bring a killed creature back, hence the dependency on
  `streamed-killed-record-save`. After its 512-identity cap forgets a kill, that
  creature can return, and killing it again counts.
- Save the count in NRSW as one unsigned 64-bit value, at most `Int64.max`, with
  a typed error beyond that. Take the next free
  `StreamedRunCodec.formatVersion`, refuse older saves and recompute the maximum
  encoded size in the codec, `SaveStore` and the tests that pin it.
  `StreamedRun.init(restoring:...)` takes the count.
- The count stays out of `stateDigest`, as gold does; tests compare it directly.
- The streamed builder in `AppleHost/SnapshotPublisher.swift` passes the count.
  The panel layout does not change.
- Docs: `docs/interfaces/save-format.md`, `docs/interfaces/world-streaming.md`,
  `docs/game-states.md` ("Level 1 and Kills 0") and the kill count in `PLAN.md`.
- Non-goals: a kill counter during play, kills per species, the level line
  (`streamed-band-progression`), any Cave Run change.

## Acceptance
- A test kills creatures in a streamed run and the count equals the credited
  deaths under Cave Run's rule, including split children. The death-pose ticks
  add nothing.
- A creature, boss add or summon that dies of old age does not count.
- Evicting a living creature adds nothing. After a kill, leaving and returning
  neither brings the creature back nor changes the count.
- The count is equal after save and load, and a creature killed before the save
  cannot be counted again. An older version and an out-of-range count are
  refused.
- The count is equal on one and on several workers, and existing digest goldens
  hold.
- A host test shows the streamed run-end summary (death, and the win panel if
  `streamed-run-won-ending` landed) with its real count. Cave Run summary tests
  pass unchanged.
- Visual check: a capture of a streamed death summary with Kills above 0 is
  opened and described.
- No showcase scenario: the count appears only in the death summary, which
  sandbox scenes do not show. `## Result` says so.
