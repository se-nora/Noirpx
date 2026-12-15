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

## Result

Closing check; docs-only. Both sub-goals were already merged
(`streamed-world-save-codec` 0.316.0, `streamed-run-save-slots` 0.328.0). This
change removes three stale statements: `docs/interfaces/world-streaming.md`
("in memory; disk persistence is `world-streaming-modified-chunk-persistence`"),
PLAN.md's streamed-world paragraph ("persist (in memory)") and PLAN.md's
pillar-4 gap row ("persistence of runs (not yet queued)"). The Scale and
performance gap cell no longer lists this goal and now lists
`streamed-save-heavy-dig-cost`. Figures (2,048 chunks, 159,383,552 bytes,
278,698,109 bytes) were checked against the source and pinned by
`ModifiedChunkStoreBoundTests` (6 passed) and `StreamedRunCodecTests` (47
passed). `scripts/replay-gate.sh --cross-check-only` passed (five OK digests).
Reviewer APPROVE after one fix round (autosave was wrongly listed as queued).
QA skipped: no visual area, docs-only diff, no AppleHost/, Noirpx.xcodeproj/,
Sources/GamePresentation/ or `.metal` path; reviewer APPROVE and tester PASS
cover every criterion. Showcase and visual check exempt (docs-only,
persistence).

`swift test -c release` and the full `scripts/replay-gate.sh` were not run in
this pass; `merge-goal.sh --checks full` runs the delivery checks.

Unverified: the iPhone memory fit of the ~152 MiB worst-case store and the
main-thread stall when reading a large slot file (Todo
`streamed-save-heavy-dig-cost`); wand state is not saved in a streamed run
(Todo `streamed-save-wand-state`); no autosave and no save on app suspension,
so iOS ending a suspended app loses an unsaved streamed run. New Planning goal
`streamed-run-suspend-save` records that gap.
