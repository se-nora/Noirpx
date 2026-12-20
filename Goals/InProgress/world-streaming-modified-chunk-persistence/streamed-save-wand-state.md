---
id: streamed-save-wand-state
title: Save the wand with a streamed run
status: inprogress
priority: 22
complexity: 5
track: noita
depends: [streamed-run-save-slots]
blocked-by: []
areas: [persistence-io, streaming, simulation-worker, wands]
group: world-streaming-modified-chunk-persistence
runner: claude
---

## Why
A streamed run saves to the Cave Run's slots without its wand: the NRSW format
(`docs/interfaces/save-format.md`, "Streamed run (NRSW)") has no wand field,
so Continue resumes a streamed run with the starting wand, full mana and no
cooldowns, and edited slots are lost. Serves PLAN.md pillar 2 (Spellcraft)
and pillar 4 (Descent and run structure).

## Scope
- `Sources/SimulationCore/Persistence/StreamedRunCodec.swift`: NRSW format
  version 3 carrying the wand's slots, mana and cooldowns. The codec never
  migrates ("Version bumps" in the save format doc), so a version-2 file is
  refused as from another game version, as version 1 is now.
- `StreamedRunCodec.maximumEncodedByteCount` grows by the wand section's
  largest size; `SaveStore.maximumStreamedDataFileBytes` (now 278,698,109)
  follows it, pinned by
  `StreamedSaveSlotMetadataTests/testStoreStreamedCapEqualsLargestCodecSave`.
- `AppleHost/SimulationWorker.swift`: the streamed save and load paths pass
  the wand controller's state through the codec.
- Docs: `docs/interfaces/save-format.md` (the version bump, the fields and the
  cap) and `docs/interfaces/world-streaming.md` ("Known limits").
- Non-goals: the explored map, in-flight projectiles, debris and explosions.
  Health is already saved (format 2 vitals).

## Acceptance
- A test: a streamed run with edited wand slots, spent mana and running
  cooldowns, saved and loaded, has equal slots, mana and cooldowns after
  Continue.
- A host test: a version-2 NRSW slot is refused with "save is from another
  game version", is not marked damaged and keeps both files byte-identical
  (as `StreamedRunSaveSlotHostTests` does for version 1).
- The NRSW version bump and the new cap are documented in
  `docs/interfaces/save-format.md`.
- Showcase scenario: exempt (persistence only).
