---
id: world-streaming-modified-chunk-persistence
title: Save and resume a streamed run
status: inprogress
priority: 5
complexity: 2
track: noita
depends: [streamed-world-save-codec, streamed-run-save-slots]
blocked-by: []
areas: [persistence-core, persistence-io, streaming]
group: world-streaming-modified-chunk-persistence
runner: claude
---

## Why
A streamed run is lost when the app quits. Chunks the player changed are kept
only in `ModifiedChunkStore`, in memory and without a size bound, and Save &
Quit in a streamed run reports that no run is active
(`docs/interfaces/world-streaming.md`, "Streamed run in the app"). A world of
16,384 × 32,768 cells cannot be saved whole, so a save has to hold the seed
plus only what differs from generation. Serves PLAN.md pillar 4 (Descent and
run structure).

## Scope
Parent of two sub-goals; this file is the closing check, not an
implementation pass.

- `streamed-world-save-codec`: a versioned, bounded encoding of a streamed
  run and a bound on the modified-chunk store.
- `streamed-run-save-slots`: Save & Quit and Continue for a streamed run
  through the existing save slots.
- Non-goals: Cave Run save formats, cloud sync, saving creatures or the
  explored map.

## Acceptance
- Both sub-goals are merged.
- PLAN.md and `docs/interfaces/world-streaming.md` describe the streamed save
  and no longer state that the store is unbounded or that a streamed run
  cannot be saved.
- `swift test -c release` and `scripts/replay-gate.sh` pass.
- Showcase scenario: exempt (persistence, covered by the host test and
  screenshots of `streamed-run-save-slots`).
