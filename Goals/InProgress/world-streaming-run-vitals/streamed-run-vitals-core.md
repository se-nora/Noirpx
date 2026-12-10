---
id: streamed-run-vitals-core
title: Health, hazard damage and death in StreamedRun
status: inprogress
priority: 16
complexity: 6
track: noita
depends: [world-streaming-host-integration, player-hp-100-fall-damage]
blocked-by: []
areas: [player, sim-rules, streaming]
group: world-streaming-run-vitals
runner: claude
---

## Why
`StreamedRun` moves a character through the streamed world but has no health:
a fall of any height, fire, lava and acid do nothing, and the run cannot end.
`CaveRun` has these rules (base health 100, fall damage above 24 cells at 2 HP
per cell, hazard contact damage with a protection timer, death with a cause),
but they live inside `CaveRun` and cannot be reused. Two copies of the rules
would drift. Serves PLAN.md pillar 5 (Player survival kit).

## Scope
- `Sources/SimulationCore/Session`: the player-vitals rules (`fallDamage`,
  hazard lookup at the body cells, `hazardDamageCause`, the damage protection
  timer, health, `Outcome` and `DamageCause`) move out of
  `Sources/SimulationCore/Session/CaveRun.swift` into one shared type that
  takes the character, a cell reader and the tick as inputs. `CaveRun` calls
  it; its behaviour and digests do not change.
- `Sources/SimulationCore/Session/StreamedRun.swift`: holds health and
  outcome, applies the shared rules each tick after the character step, reads
  hazards only from resident cells (a non-resident cell is no hazard and stays
  solid for collision as today), and stops advancing the character once the
  outcome is not playing. The state digest includes health, the protection
  timer and the outcome.
- The streamed simulation's `ownerBodyCells` is set to the character's body
  cells each tick, as `CaveRun` does, so body-aware material rules see the
  player.
- Docs: `docs/interfaces/world-streaming.md` (the `StreamedRun` section).
- Non-goals: the app side (`streamed-run-vitals-host`), creature damage,
  typed damage and status effects, healing, a win condition, any change to
  damage numbers.

Assumption: the streamed run uses Cave Run's numbers unchanged; balance for a
32,768-cell descent is a later goal once the run is playable.

## Acceptance
- All existing `CaveRun` golden digests and `scripts/replay-gate.sh` pass
  unchanged.
- Tests on `StreamedRun`: a fall of 24 cells costs no health and a fall of 34
  cells costs 20; standing in fire, in lava and in acid each lowers health and
  sets that cause; the protection timer spaces repeated hits as in `CaveRun`;
  health 0 gives a died outcome with the last cause and later inputs no longer
  move the character.
- A parity test feeds one fall and one hazard contact to both runs and gets
  the same health and cause.
- `StreamedRunReplayTests` pins a new golden that includes health and
  outcome; two runs with one seed, start and inputs match.
- Showcase scenario: exempt (core rules with no host path); the visible
  result ships with `streamed-run-vitals-host`.
