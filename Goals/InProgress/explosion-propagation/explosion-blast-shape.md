---
id: explosion-blast-shape
title: Round blast with distance falloff, wall shadowing and a crumbled rim
status: inprogress
priority: 18
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-engine, sim-rules]
group: explosion-propagation
runner: claude
---

## Why

`Simulation.applyExplosion` (`Sources/SimulationCore/Session/Simulation.swift:1996` onward) destroys a Chebyshev square around the center: the crater has corners, a cell at the edge is hit as hard as the center (`destroyChance = power - hardness`, no distance term), and a blast passes through an indestructible wall as if it were air. A crater that is round, weaker toward the rim and stopped by what it cannot break is what makes cover, tunnels and chain reactions readable (PLAN.md pillar 1).

## Scope

`applyExplosion` and the constants in `Sources/SimulationCore/Entities/ExplosionConstants.swift`; material hardness values stay as they are.

- Shape: a cell is inside the blast when `dx*dx + dy*dy <= radius*radius`.
- Falloff: the power that reaches a cell decreases with its distance from the center, full at the center and lowest at the rim. Integer arithmetic only; the formula and its constants are named in `ExplosionConstants.swift`.
- Shadowing: power travels from the center to a cell along an integer line. An indestructible cell on that line stops it (cells behind a `sanctuaryWall` are untouched); a destructible cell on the line that survives the blast absorbs power in proportion to its hardness, so thick rock shields what is behind it.
- Rim: a `solid` cell that the remaining power cannot destroy but that receives at least half of what destruction needs becomes `sand`. Assumption: crumbled rock is ordinary sand; no new material.
- Everything else keeps its current behavior and order: fire and steam conversion, gunpowder chaining through `pendingExplosions`, debris spawn, rigid-body impulse, blast flash, the audio event, `maxBlastCellsPerTick` and `maxChainDepth`.
- The result is deterministic and independent of the schedule: the same keyed draws on scan and on phased with any worker count.
- Rule change, hard cutover: golden digests re-recorded with `scripts/regenerate-golden-digests.sh`, `SaveCodec.rulesVersion` bumped.
- Showcase: add or update one scenario in `Sources/SandboxScenarios/Scenarios/` (`ExplosionFlash.swift`, id `explosion-flash`, is the nearest existing one) that sets off a blast beside an indestructible wall and in open rock.

Non-goals: damage to creatures and the player (`explosion-damage-events`), camera shake (`explosion-camera-shake`), a multi-tick pressure wave, new debris kinds, changes to the queue (`sim-explosion-queue-ring`).

## Acceptance

- [ ] Unit test, open rock: after one explosion of radius r in uniform `solid`, no cell with `dx*dx + dy*dy > r*r` changed, and the destroyed set is symmetric under the four axis mirrors up to the keyed random draws (assert on a power high enough that destruction is certain inside the inner half radius).
- [ ] Unit test, falloff: with a power for which the center is destroyed and the rim is not, the destroyed fraction per distance ring is non-increasing with distance.
- [ ] Unit test, shadow: with a `sanctuaryWall` column between the center and a region, no cell of that region changes, while the mirrored region on the open side does.
- [ ] Unit test, rim: at least one `solid` cell becomes `sand` in the open-rock case and none does beyond the radius.
- [ ] Existing chain-reaction, debris and blast-flash tests pass with expectations updated only where the shape changed.
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with re-recorded goldens; phased digests are equal across 1, 2 and 4 workers on an explosion scene.
- [ ] `SimBenchmark --phased` on `FireOilBurn` P95 tick is within 10% of `main` (local Release, both numbers in the Result).
- [ ] The scenario test asserts, within the time box, a surviving cell behind the wall and a destroyed cell at the same distance in the open; the MP4 path from `CaptureComparison` is in the QA evidence.

## Result
