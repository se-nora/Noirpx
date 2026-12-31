---
id: store-round-trip-walkable-band
title: Make the store round trip test pass in every daily world
status: inprogress
priority: 2
epic: testing
depends: [noita-view-width]
areas: [tests-infra]
runner: claude
complexity: 3
---

## Why

`StreamedRunTests/testStoreRoundTripThroughSession` starts from the day's world seed but always plays in the gallery of
band 0. In some worlds that gallery cannot carry the script, so the test fails on `main` on such a day and stops every
delivery, with no fault in the product.

Measured on `main` at e1af4fd8b (509 x 318 view) with `NOIRPX_WORLD_SEED=<seed>`:

- 14874970912304828115: the start is still falling after 60 ticks, then the walk right never evicts chunk(P).
- 2090169817892159613: no rock ceiling within 200 rows above the gallery floor, so the painted sand is not enclosed.
- 10118867142871492405: the walk right never evicts chunk(P); the same walk in the save and resume test stops at x 9336.

`StreamedRunSaveResumeTests` had the same weakness. `noita-view-width` fixes it there: the script plays in the first
band whose gallery can carry it, only the gallery's shape may move it on, and a lost chunk still fails the test.

## Scope

- `Tests/SimulationCoreTests/StreamedRunTests.swift`, sharing the band choice with `StreamedRunSaveResumeTests` instead
  of copying it.
- Look for other world tests that walk a fixed band's gallery from a daily seed, and fix those with the same weakness.
- Non-goals: changes to world generation or streaming; pinning a seed; skipping the test in a world.

## Acceptance

- The test passes for the three seeds above and for the current day's `DailyWorld.seeds`.
- Only the gallery's shape moves the script to another band, and the reason is printed. If no band can carry it, the
  test fails.
- The assertions on eviction, storing, reinstalling and regeneration are kept. A deliberate fault, a stored chunk
  regenerated instead of reinstalled, still fails the test; `## Result` shows the output.
- `## Result` lists the other tests looked at and what was found, with the seeds used.

## Result

The store round trip, the save and resume test and the streamed debris resume test play in the first band whose gallery
carries their script (`GalleryBandTestSupport.inFirstCarryingBand`), and print why they pass over a band as they do
so. Only a failure of the gallery's shape moves on: the character does not settle, no rock ceiling, a walk stops short
of the watched chunk's eviction or return, or no pocket for the debris. The run has to be playing still, so a death
does not read as shape. No band left is a failure. A lost or regenerated chunk fails the test in the band where it
happens. Tests only, so no showcase scenario.

The scripts measure the streaming, not survival, so the debris resume and save and resume scripts boost health while
they walk, as the round trip already did: in seed 12493738440569419379 the debris walk right in band 0 died of a fall
at x 9237. Health goes back to the maximum, or just under it for a hurt character, before anything is saved.

On the walk back, the debris resume test moves on only when the start chunk never came back, the particle held in it is
still held, and the chunk is farther from the view than `StreamedWorld.priorityLoadGap`. The held particle is checked
on every tick until the chunk returns, and after it all debris has to land.

Seeds used: the three above and the `DailyWorld.seeds` of 2026-12-31 UTC (16705307322964617602, 949473040198359368,
12342844816165159536, 14701674833816063454, 12493738440569419379). All eight pass. Before the change, the round trip
failed for the three seeds above and for 12493738440569419379.

Bands passed over (band 1 carried each):

| Seed | Round trip and save and resume | Debris resume |
| --- | --- | --- |
| 14874970912304828115 | start still falling after 60 ticks | walk right stops at x 9309, start chunk resident |
| 2090169817892159613 | no rock ceiling within 200 rows | band 0 |
| 10118867142871492405 | walk right stops at x 9336 | walk right stops at x 9336 |
| 12493738440569419379 | start still falling after 60 ticks | band 0 |

Other tests looked at:

- `DebrisSaveTests.testStreamedRunResumeMatchesUninterrupted` had the same weakness (failed for 14874970912304828115,
  10118867142871492405 and, by the fall above, 12493738440569419379). Fixed.
- Passed for all eight seeds, unchanged: `StreamedRunTests` `testGalleryWalk`,
  `testPriorityRunKeepsGrownViewResident`, `testRunFollowsPriorityPolicy` and `testFocusPolicyGrownViewHoleCount`,
  `StreamedRunVitalsTests.testNonResidentLavaIsNoHazard` and `DebrisSaveTests.testResumeWithDebrisAgainstPlayerBody`.
- Read only, because they do not walk or do not start from the daily seed: `ThermalLongRunTests`, `AmbientLevelTests`,
  `StreamedRunReplayTests`, `StreamedCreatureSpawnPlanTests`, `StreamedBandPaletteTests`, `StreamingBenchmarkTests` and
  the streamed scenarios in `SandboxScenarios`.

Deliberate fault: in `StreamedWorld`, a stored chunk was regenerated instead of reinstalled (`content.cells.isEmpty`
added to the `store.remove` branch), then reverted. `testStoreRoundTripThroughSession` failed for seed
14874970912304828115 (band 1):

```
GalleryBandTestSupport.swift:122: XCTAssertTrue failed - the paint is kept: ChunkPosition(x: 144, y: -96) at tick 676
GalleryBandTestSupport.swift:124: XCTAssertEqual failed: ("true") is not equal to ("false") - installed from the store: ChunkPosition(x: 144, y: -96) at tick 676
StreamedRunTests.swift:410: XCTAssertTrue failed - the walk left reinstalls chunk(P) from the store
StreamedRunTests.swift:411: XCTAssertEqual failed: ("solid") is not equal to ("sand")
StreamedRunTests.swift:413: XCTAssertTrue failed - chunk(P) cells equal the stored content
```

It failed in the same five places for seed 16705307322964617602 (band 0, chunk (144, -37)), and also at line 414,
`chunk(P) thermal equals the stored content`.

Deliberate debris faults: in `Simulation.advanceDebris`, then reverted.
`DebrisSaveTests.testStreamedRunResumeMatchesUninterrupted` failed for seed 16705307322964617602 in band 0 both times,
without passing over a band.

Held debris dropped while its chunk is evicted (particle 4, once particle 3 has landed):

```
DebrisSaveTests.swift:198: XCTAssertTrue failed - held debris waits for its chunk: tick 6
DebrisSaveTests.swift:198: XCTAssertTrue failed - held debris waits for its chunk: tick 7
DebrisSaveTests.swift:198: XCTAssertTrue failed - held debris waits for its chunk: tick 8
DebrisSaveTests.swift:198: XCTAssertTrue failed - held debris waits for its chunk: tick 9
DebrisSaveTests.swift:198: XCTAssertTrue failed - held debris waits for its chunk: tick 10
DebrisSaveTests.swift:211: XCTAssertTrue failed - the start chunk came back
```

Debris that never lands after its chunk returns (particle 4 stays held for good):

```
DebrisSaveTests.swift:212: XCTAssertEqual failed: ("DebrisState(particles: [SimulationCore.DebrisParticle(id: 4, material: SimulationCore.Material.sand, ..., lifetimeTicks: 120, age: 0, ...)], nextId: 10, queuedThrows: [])") is not equal to ("DebrisState(particles: [], nextId: 10, queuedThrows: [])") - all debris has landed
```

Not verified: none of the eight seeds moves the debris resume test to another band on its walk back, so that
`Unwalkable` branch has only been read. No app files changed, so the app was not built or launched here.

Left as is: after the save point the debris resume and save and resume tests walk on with full or nearly full health,
as before this change, so a deadly drop there in another day's world would fail them without a product fault.

Short chain: complexity 3, tests only, no hard area. The review's APPROVE with its acceptance map is the acceptance.

QA skipped: tests only (area `tests-infra`, no app, rendering or `Sources/` change); the review's APPROVE and the
`scripts/checks.sh --quick` run cover every acceptance criterion with command results.
