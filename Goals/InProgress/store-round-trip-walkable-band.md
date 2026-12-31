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
