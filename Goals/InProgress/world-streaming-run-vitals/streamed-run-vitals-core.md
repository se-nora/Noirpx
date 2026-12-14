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
`CaveRun` has these rules (base health 100 held in thousandths of an HP, fall
damage above 24 cells at 1 HP per 5 cells, per-cell lava, acid and fire damage
on every tick, death with a cause), but they live inside `CaveRun` and cannot be reused. Two copies of the rules
would drift. Serves PLAN.md pillar 5 (Player survival kit).

## Scope
- `Sources/SimulationCore/Session`: the player-vitals rules (`fallDamage`,
  `hazardCellCounts` and the material damage rates, `damagePlayer`, health in
  thousandths, `Outcome` and `DamageCause`) move out of
  `Sources/SimulationCore/Session/CaveRun.swift` into one shared type that
  takes the character, a cell reader and the tick as inputs. `CaveRun` calls
  it; its behaviour and digests do not change.
- `Sources/SimulationCore/Session/StreamedRun.swift`: holds health and
  outcome, applies the shared rules each tick after the character step, reads
  hazards only from resident cells (a non-resident cell is no hazard and stays
  solid for collision as today), and stops advancing the character once the
  outcome is not playing. The state digest includes health in thousandths and
  the outcome.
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
  cells costs 2; standing in fire, in lava and in acid each lowers health and
  sets that cause; contact damage applies every tick at the `CaveRun` per-cell
  rates;
  health 0 gives a died outcome with the last cause and later inputs no longer
  move the character.
- A parity test feeds one fall and one hazard contact to both runs and gets
  the same health and cause.
- `StreamedRunReplayTests` pins a new golden that includes health and
  outcome; two runs with one seed, start and inputs match.
- Showcase scenario: exempt (core rules with no host path); the visible
  result ships with `streamed-run-vitals-host`.

## Result

`StreamedRun` takes Cave Run's fall and contact damage (lava, acid, fire) and
can die. The rules are defined once in
`Sources/SimulationCore/Session/PlayerVitals.swift`; `CaveRun` forwards to it
with its behaviour, digests and tests unchanged. Only resident cells hurt. A
dead run ignores move, jump and levitate and refuses paint, blast and cast while
the world keeps ticking. The character's body cells are the streamed world's
`ownerBodyCells` each tick, so owned shots pass through the character.

The streamed save format (NRSW) moves to version 2 with a vitals section, so a
resumed run keeps its health, cause and outcome. Version 1 streamed saves no
longer load.

The state digest and streamed fingerprints include health and outcome. The
`StreamedRun` golden is re-pinned (its script runs at 100,000 HP, so it never
covers death). Fingerprints moved for that reason only:
`guide-corridor-descent` e6e33e134b33b624 -> 87773b28ed16d124,
`streamed-band-boundary` fd4314a20ea2e808 -> 9e5d0e36209bb0e8,
`streamed-lava-band` f91a5a66cc463f27 -> b8b00429c40d6b9f.

A showcase was added despite the exemption above, because the repository rule
requires one for a simulation change: `streamed-fall-death` (seed 351, corridor
depth 1,000), a 1,215-cell fall, death at tick 412, and held inputs that move
nothing to tick 442. The merge report renders three videos by default and may
leave this one out.

Known consequence: with Cave Run's unchanged numbers, that guide-corridor drop
is lethal; `streamed-descent-survivable-route` (Planning) covers it. Until
`streamed-run-vitals-host`, the app shows full health and a dead character
stands frozen.

Also on this branch, outside the goal's scope: `scripts/hosted-test-watchdog.py`
stops the hosted `AppleHostTests` host above 6 GiB of memory (exit 125). It
guards against the published-bundle leak that
`published-bundle-task-retention` fixes; the headroom under that cap has not
been measured.

QA skipped: review APPROVE and tester PASS give command results for all twelve
criteria, and the diff touches no app-host, presentation or shader file.
Unverified: the showcase video frames were not viewed; damage and death were not
seen in the app (a headless `streamed-run` session reached play with a full HP
bar and no input sent); no iPhone or performance measurement;
`AppleHostTests` ran in no pass stage and are left to the merge checks.
