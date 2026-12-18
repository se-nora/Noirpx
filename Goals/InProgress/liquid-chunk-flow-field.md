---
id: liquid-chunk-flow-field
title: Coarse per-chunk liquid flow field for snapshot consumers
status: inprogress
priority: 28
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-engine, persistence-core]
runner: claude
---

## Why

Liquids move cells but publish no velocity, so nothing can be carried by a current: `character-liquid-coupling` is blocked on a flow query, and rigid bodies, creatures and audio need the same one. `docs/interfaces/liquid-flow-velocity.md` chooses a coarse field: one mean displacement per chunk per tick, derived from the liquid moves the tick already makes. This goal implements that field and its read-only query (PLAN.md pillar: a simulated world that pushes back on everything in it).

## Scope

Types and state (`Sources/SimulationCore`):
- `FlowVelocity { dx: Int16, dy: Int16 }`, Q8 cells per tick, each component clamped to +/-2048. It is a separate type from the audio `CellVelocity` (`Session/CellVelocity.swift`, Int8).
- `Material.isLiquid: Bool` as the single definition of the liquid set, seven materials: water, oil, lava, acid, blood, slime, magicLiquid. Steam and fire are gases and pitch blocks the character like a solid (`Material.blocksCharacter`, `Material.swift:69-73`); none of them is a liquid and none records flow. The private `isLiquid` in `SteamBehavior.swift:83` means only water and oil, a different set, so it is renamed for what it tests.
- `Simulation.chunkFlows: [ChunkPosition: FlowVelocity]`.

Recording:
- A move is recorded where an action is applied, not inside `set()`: at the application of `verticalMove` and of each source/destination pair, where both ends are known. This holds at the scan apply block in `Simulation.advance` and in `PhasedWorker.apply(_:)`.
- Only a cell whose material `isLiquid` and whose position changed this tick is recorded. Its displacement is credited to the chunk of its destination cell. A liquid displaced upward by a sinking solid counts as a liquid move.
- Per chunk the accumulator is (sum dx, sum dy, count) in whole cells. Phased workers keep their own accumulators and `mergePhasedWorkers` adds them; integer sums are order-independent, so the result does not depend on worker count.
- After the material pass: `flow = (sum * 256) / count` per component, integer division truncating toward zero, then clamped. A chunk with count 0 has no entry.
- Lifecycle: `chunkFlows` is cleared at the start of every `advance()`. A chunk whose liquid stopped has no entry on the next tick. A chunk outside `activeChunks` or unloaded by `StreamedWorld` has no entry.

Publication:
- `SimulationSnapshot.chunkFlows`, sorted by (chunkY, chunkX), and `SimulationSnapshot.liquidVelocity(at:)`: the chunk's flow when the cell at that position is liquid, zero otherwise (non-liquid cell, chunk without entry, position outside the world).
- The field is simulation state that consumers feed back into the world, so it is both hashed and saved. `SimulationSnapshot.digestVersion` goes from 20 to 21 with chunk flows appended after rigid bodies in sorted chunk order (dx then dy, Int16 little-endian). `Simulation.loadCaveRun` (`Simulation.swift:578-603`) recomputes the digest of the restored snapshot and rejects a mismatch, so a hashed field must round-trip: `SaveCodec` persists `chunkFlows`. The design note's "in the digest, not saved" rule is replaced by this one.
- All golden digests are re-recorded with `scripts/regenerate-golden-digests.sh` in the same change (hard cutover; older saves are rejected by the existing version check).

Docs: `docs/interfaces/liquid-flow-velocity.md` (the remaining `ChunkFlow { vx, vy }` mentions become `FlowVelocity { dx, dy }`; the save and digest rows state the rule above) and `docs/interfaces/snapshots-digest.md` (v21 layout).

Non-goals: any consumer of the field (`character-liquid-coupling` and later goals), per-cell velocity storage, changes to `ChunkSnapshot`, horizontal velocity or pressure rules (`material-horizontal-velocity`, `velocity-pressure-spread`, `liquid-pressure-squirt`, `liquid-u-tube-leveling`).

## Acceptance

- [ ] Unit test, controlled chunk: 10 water cells with known displacements in one tick give exactly the hand-computed `FlowVelocity`; a chunk whose only moves are sand has no entry; `liquidVelocity(at:)` is zero on a sand cell and on a still pool, non-zero in a flowing channel.
- [ ] Unit test, lifecycle: a chunk that had flow on tick N and no liquid move on tick N+1 has no entry on tick N+1.
- [ ] Unit test, clamp: displacements that exceed the cap give exactly +/-2048.
- [ ] `chunkFlows` and the v21 digest are identical per tick for scan run twice, and for phased with 1, 2, 4 and 8 workers, on the `--phased` benchmark scenes (extend `PhasedScheduleTests`; `scripts/phased-replay-gate.sh` passes).
- [ ] Save round trip: a Cave Run saved on a tick with non-empty `chunkFlows` loads without `digestMismatch`, and the continued run matches the uninterrupted run digest for digest for at least 120 further ticks.
- [ ] `scripts/replay-gate.sh` passes with re-recorded goldens; the diff of `GoldenDigests.swift` is the only golden change.
- [ ] `SimBenchmark --phased` P50 tick on each scene is within 5% of `main` (local Release, both numbers in the Result).
- [ ] `grep -rn "ChunkFlow\b" docs Sources` prints nothing.
- [ ] Showcase: none expected. The field has no visible or behavioral effect until a consumer lands; the Result says so.

## Result

Landed: `FlowVelocity` (Q8 cells per tick, components clamped to +/-2048), `Material.isLiquid` (seven materials), `Simulation.chunkFlows`, `SimulationSnapshot.chunkFlows` and `liquidVelocity(at:)`. Moves are recorded where they are applied, in the scan block and in `PhasedWorker.apply(_:)`. The snapshot digest is v21, and the flow block is saved in Beacon v1, Cave Run v3, run v7 and NRSW v4. `rulesVersion` stays 27. The field is observation-only: nothing reads it yet. Docs: `docs/interfaces/liquid-flow-velocity.md`, `docs/interfaces/snapshots-digest.md`.

Checks: reviewer APPROVE (4 rounds plus a focused re-review). Tester PASS on `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`, exit 0 (xctest 3706 passed / 47 skipped, swift-testing 65, warning gate PASS). The phased replay gate and ThreadSanitizer are clean. The replay gate passes with re-recorded goldens. Delivery runs `--checks full`. QA ACCEPT WITH LIMITS, PO ACCEPT.

Unverified:

1. **Benchmark: "P50 within 5% of `main`" is NOT proven.** Phased P50 in microseconds, main -> branch, one run each:

   | scene | 1 worker | 2 workers | 4 workers |
   | --- | --- | --- | --- |
   | sand_avalanche | 6719 -> 6804 (+1.3%) | **4465 -> 4728 (+5.9%)** | 4515 -> 2847 (-36.9%) |
   | water_oil_pool | 114465 -> 101029 (-11.7%) | 70972 -> 56032 (-21.0%) | 57634 -> 39563 (-31.4%) |
   | fire_oil_burn | 94325 -> 95000 (+0.7%) | **54318 -> 59481 (+9.5%)** | 46930 -> 39031 (-16.8%) |
   | idle_cave | 254 -> 257 (+1.2%) | 232 -> 224 (-3.4%) | 225 -> 211 (-6.2%) |
   | cave_run_512x256 | 1181 -> 796 (-32.6%) | 803 -> 604 (-24.8%) | 521 -> 449 (-13.8%) |

   Two cells are over 5% (bold). The same run has other cells up to 37% faster, and scan P50 swings (fire_oil_burn 219299 -> 144283 us), so noise dominates. Instruction counts moved +0.26..0.30% and every SimBenchmark cell digest is identical. An alternating re-measure could not run in this pass (SimBenchmark execution denied); follow-up goal `liquid-flow-bench-remeasure`.
2. 8 workers were tested only on a reduced water-into-oil scene; the other scenes only with 1, 2 and 4 workers, reduced.
3. The 120-tick continuation test exists only for Cave Run v3. Beacon v1, run v7 and NRSW v4 have round-trip and validation tests only.
4. 35 `Tests/ScenarioFingerprints` files changed besides `GoldenDigests.swift`. This is inherent to digest v21, because fingerprints include the session digest.
5. Showcase: none. The field has no consumer and no visible or behavioral effect until `character-liquid-coupling` lands. This is not a visual goal, so there was no visual check.
6. Deliberately not recorded, each pinned by a test: the steam-swap fallback, explosions, debris, rigid bodies, command writes.
7. `grep -rnw ChunkFlow docs Sources` prints nothing. The literal `ChunkFlow\b` also matches longer intended names such as `invalidChunkFlow` and `validateChunkFlow`.
8. An untracked comment-only stub, `Tests/SimulationCoreTests/ScratchExploreTests.swift`, remains in the worktree (rm denied). It is not committed.
