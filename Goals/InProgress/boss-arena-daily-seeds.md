---
id: boss-arena-daily-seeds
title: Check generated worlds on five daily seeds instead of large sweeps
status: inprogress
priority: 1
track: tooling
depends: []
blocked-by: []
areas: [worldgen]
runner: claude
complexity: 4
---

## Why

The project owner finds merges too slow and asked that `BossArenaGenerationTests` run only five seeds. The seeds are
to be random but replayable: drawn from a starting seed that comes from the current day, and that starting seed is
logged when a test fails. Other tests that generate too many worlds get the same change. The owner wants this
shipped ahead of other work, because it shortens every later merge check.

`test-suite-profile-and-prune` measured `BossArenaGenerationTests` at 1602 s, of which one 300-world test took 1045 s,
and the 80-world nest sweep at 570 s.

## Scope

- One shared source of five daily seeds for the tests, with an environment variable that replays a starting seed.
- World sweeps that check a rule every generated cave must keep use those seeds.
- Tests whose expectations were measured on particular seeds, or that need a large sample, keep their seeds.

## Acceptance

- `BossArenaGenerationTests` generates its level-8 fixture for five seeds only.
- The same day, or the same starting seed, gives the same five seeds.
- A failing test that uses the daily seeds names its starting seed, and the log names it even after a crash.
- Every converted rule holds for many starting seeds, measured, so that no day blocks merges at random.
- Tests only: no app source changes and no showcase scenario.
