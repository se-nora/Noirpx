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

Blasts are round, weaken with distance, are stopped by indestructible walls and shielded by surviving rock, and leave sand from rock they cannot destroy.

**Rule.** A cell is reached when `dx*dx + dy*dy <= r*r` around `ExplosionInput.blastOrigin` (defaults to the center; an explosive projectile that hits an indestructible cell blasts from the last free cell of its path, which goes beyond the brief). Power is `power - (power*d2*50)/(r2*100)`. On the integer line from the origin, a surviving cell absorbs 50% of its hardness and an indestructible cell blocks. A `solid` cell that is not destroyed and has `2*received >= hardness` becomes sand. Heating, debris velocity and impulse keep the Chebyshev distance, and `ResidentSimulation` keeps the square rule. `rulesVersion` 17 -> 18.

**Bombs dig much less** (radius 3, power 100, 20 ticks; destroyed / crumbled): sand 693/0 on main, 227/0 now; rock 88/0 on main, 5/179 now. Tuning is follow-up `explosion-power-tuning`.

**Evidence.** `checks.sh --quick`: 2217 XCTest passed, 37 skipped, 31 Swift Testing, replay cross-check and warning gate pass. `replay-gate.sh` and `phased-replay-gate.sh`: 8 tests each, run before the last source edits (the later quick run covers the cross-check and the 1/2/4-worker blast test). No golden moved: the goldens do not exercise explosions. Fingerprints: `explosion-flash` moved (blast shape), `explosion-blast-shape` is new. One fixture changed: the debris-deposit case in `SimulationResidencyTests` uses power 200 (was 100), assertions unchanged. macOS Release built and the scenario was reached headless by the sandbox route.

**Benchmark** (`SimBenchmark --phased`, FireOilBurn P95 us, median of 3 alternating local Release runs, main -> branch): 1 worker 270696 -> 291118 (+7.5%), 2 workers 149762 -> 128063 (-14.5%), 4 workers 157285 -> 97342 (-38%). By fastest run, 1 worker is +12%. The machine was loaded (1-min load 5.9 to 35.9) and main alone varied 3.3x at 1 worker, so a 10% difference is not resolvable. The scene never explodes; its digest is identical in all six runs.

**Media** (worktree-local): `.goal/showcase/explosion-blast-shape.mp4`, `.goal/showcase/explosion-flash.mp4`; captures `build/launch/blast-crater/early.png` (tick 4), `build/launch/blast-crater-mid/mid.png` (tick 18), `build/launch/blast-crater/end.png` (tick 22; `blast-crater/mid.png` is also tick 22).

**Limits.** The crumble test asserts only the cells within distance 2. The 512-cell cap truncates in y-then-x order, and diagonal staircase walls may leak (both in `PLAN.md`). Deferred wording: `PLAN.md` "loose rims" should say crumbled rock falls as sand into the crater, and the scenario's duration comment overstates how visible the pocket is (in `explosion-power-tuning`). Missing edge-case tests are `explosion-blast-edge-tests`.

**Unverified.** Benchmark parity on a quiet machine; tick cost of a scene that explodes; MP4 frames; the flash at ticks 9 and 10; iOS build and any device.
