---
id: streamed-killed-record-save
title: Keep streamed kills across save and restore
status: todo
priority: 20
complexity: 5
track: noita
depends: [streamed-creature-simulation, streamed-run-save-slots]
blocked-by: []
areas: [persistence-core, streaming, entities]
group: world-streaming-creatures
runner: claude
refinement-costs: 4.68
refinement-costs-architect: 1.87
refinement-costs-manager: 2.31
refinement-costs-po: 0.50
---

## Why
The record of killed spawns lives only in the running session, so a restored
streamed run brings back every creature the player killed. Their dropped gold
is saved, so reloading also lets the same creature pay again, which would
undermine the streamed sanctuary shop. Serves PLAN.md pillar 3 (Hostile
caves).

## Scope
- The streamed save (NRSW, `StreamedRunCodec`) gets one section with the killed
  record of `StreamedCreatures`: the entries (spawn chunk and index) oldest
  first, at most the record's existing cap (512). Do not sort: the order decides
  which kill is forgotten next.
- Restoring a streamed run feeds the record back into `StreamedCreatures` before
  its first population step.
- Encode and decode enforce the same limits (count within the cap, chunk inside
  the world, index in the spawn plan's range, no duplicates) with typed errors;
  a new error case is mapped to a player-facing persistence category.
- Take the next free `formatVersion` on current `main` (`player-knockback` also
  bumps it) and recompute the maximum encoded size in the codec, in
  `SaveStore` and in the tests that pin it. Older streamed saves are refused,
  as earlier NRSW changes did; no migration.
- No rules version change: simulation rules and replay goldens stay as they are.
- Non-goals: saving living creatures' position or health, split children or
  minions; changing the cap, eviction, spawn planning or gold rules.
- Accepted limits, to be documented: a split parent that was killed stays dead
  after a load, so its living children and their gold are gone; after 512 later
  kills the oldest creature can return; a later spawn-plan change can make an
  old entry suppress a different creature.

## Acceptance
- A test kills a planned spawn, saves and restores: it is absent on the first
  step and after leaving and re-entering its chunk, so it cannot drop gold
  again, while an unkilled planned spawn returns.
- A codec round trip keeps the entries and their order, and re-encoding gives
  identical bytes. With a full record, the next kill after a restore forgets the
  same entry as in an uninterrupted run.
- Decoding more than 512 entries, a chunk outside the world, an index outside
  the plan's range or a duplicate fails with a typed error; a truncated section
  fails with the existing truncation error. The save mutation test covers the
  new section.
- A save in the previous format version fails with `unknownFormatVersion`, is
  reported as from another game version and does not mark the slot damaged.
- A host test covers kill, Save & Quit, then Continue.
- The existing streamed resume tests pass; replay goldens and scenario
  fingerprints do not change.
- `docs/interfaces/save-format.md` documents the format change, and
  `docs/interfaces/world-streaming.md` and any other doc that says killed
  creatures return after a load or names the old format version is updated.
- `## Result` says that no showcase scenario was added because scenarios do not
  exercise save and restore, and that existing streamed saves stop loading.
