---
id: streamed-world-save-codec
title: Versioned save encoding for a streamed run
status: inprogress
priority: 19
complexity: 7
track: noita
depends: [world-streaming, world-streaming-host-integration]
blocked-by: []
areas: [persistence-core, sim-engine, streaming]
group: world-streaming-modified-chunk-persistence
runner: claude
---

## Why
`StreamedWorld` keeps evicted chunks that differ from generation in
`ModifiedChunkStore`, which lives in memory and has no size bound, and nothing
can encode a `StreamedRun`. A streamed save cannot hold the world's 537 million
cells; it has to hold the seed and only the chunks that differ from what the
generator produces, in a format that rejects data it cannot trust. Serves
PLAN.md pillar 4 (Descent and run structure).

## Scope
- `Sources/SimulationCore` (the persistence code next to `SaveCodec`): encode
  and decode of a `StreamedRun`: format version, the generator's terrain
  version, world seed, tick, random state, focus and install backlog state,
  the character, the modified-chunk store, and every resident chunk that
  differs from generation (unmodified resident chunks are regenerated on
  load). Fields that later goals add to `StreamedRun` extend this format with a
  version bump.
- `Sources/SimulationCore/World/ModifiedChunkStore.swift`: a stated bound in
  chunks and bytes. Assumption: when the bound is reached the oldest stored
  chunk that is farthest from the focus reverts to generated content, the
  count of reverted chunks is published as telemetry, and the bound is sized
  so a full descent with heavy digging stays below it (the pass measures and
  states the case). The bound is part of the format and of the replay claim.
- `StreamedWorldGenerator` exposes a terrain version constant that changes
  with any change to generator output.
- Decoding is fail-closed: an unknown format version, another terrain version,
  a truncated or oversized input, a chunk outside the world, a duplicate chunk
  or a count above the bound is an explicit error and creates no run.
- Docs: `docs/interfaces/world-streaming.md` ("Modified chunks", a save
  section) and `docs/interfaces/save-format.md`.
- Non-goals: files, slots and UI (`streamed-run-save-slots`), migration
  between terrain versions (a save from another terrain version is rejected),
  compression beyond what the existing codec uses, Cave Run formats.

## Acceptance
- Resume equals uninterrupted: a scripted run of N + M ticks and a run of N
  ticks, encode, decode, then M ticks give byte-identical state digests, for a
  script that digs, evicts the dug chunks and returns to them.
- Encode, decode, encode gives byte-identical data.
- Tests reject, each with its own error: unknown format version, other
  terrain version, truncated input at every section boundary, a chunk position
  outside the world, a duplicate chunk, a chunk count above the bound.
- A test fills the store to its bound and shows the revert rule, the
  telemetry count and that memory stays under the stated byte bound; the
  encoded size at the bound is stated in the Result.
- Existing streamed goldens are unchanged unless the bound changes eviction in
  a pinned script, in which case the Result lists the regenerated goldens and
  why.
- `swift test -c release` and `scripts/replay-gate.sh` pass.
- Showcase scenario: exempt (persistence core, no visible change).

## Result

`StreamedRunCodec` encodes and decodes a streamed run (format "NRSW" 1,
fail-closed) and `ModifiedChunkStore` is bounded. A decoded run matches the
uninterrupted one over 600 ticks, with one worker before the save, four after
it and a fresh camera. No file, slot or UI calls the codec yet
(`streamed-run-save-slots`).

Figures (Release, this Mac):
- Store bound 2,048 chunks; payload bound 159,383,552 B (152.0 MiB).
- Encoded size at the bound 8,415,333 B (generated content with one painted
  cell per chunk, not the worst case; format maximum 278,698,102 B).
- Encode 44-49 ms, decode 47-48 ms at the bound.
- Heavy dig (scripted focus path, one painted cell per chunk): 1,536 chunks
  kept (1,506 stored, 30 still resident), 0 reverted.

Deviations:
- Acceptance asks for "install backlog > 0" at the save point. It is 0 at this
  save point. The resume test saves with priority installs pending instead.
- A character outside the world's cells but inside the coordinate bounds loads;
  only one beyond the bounds is rejected (a live run can reach there).
- The install backlog is not stored; it is recomputed after load from the
  caller's camera.
- The generator fingerprint is pinned to current `main` output (biome bands
  changed it during this goal); `terrainVersion` stays 1 because no version-1
  save exists.
- Queued paint strokes and painted blasts are saved. A queue over the brush
  cost limit makes the save fail; the caller can save one tick later.
- Projectiles, debris and explosion effects in flight are not saved. A
  character with non-default perks is refused.

Existing streamed goldens and scenario fingerprints are unchanged. QA ran; no
visual check (no visual area or path); showcase exempt.

Unverified: iPhone memory and timing; peak memory while decoding; encoded size
and time for content-heavy chunks; the time of the worst-case restored brush
tick (about 0.76 s, extrapolated, not measured). The full release test suite
and the app builds run in the delivery checks.
