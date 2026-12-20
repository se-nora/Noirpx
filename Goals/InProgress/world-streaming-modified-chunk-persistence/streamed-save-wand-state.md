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

## Result
Delivered NRSW format 5: the streamed save carries the wand (capacity, active
slot, stats, slots with blueprint ids, cooldowns and modifier flags, plus
current mana) in a new section between vitals and commands. The Scope text
above (format 3, cap 278,698,109, refusing version 2) is superseded by main:
the format was already 4, so this is v5, the cap goes from 278,710,402 to
278,710,596 (+194 = 18 + 8 x (7 + 15), longest blueprint id
`gunpowder_blast`), and v1 to v4 files are refused as "Slot N: save is from
another game version" without a damage mark. `SimulationWorker` passes the
wand controller through the codec on save and load; New Run and Restart use
`WandController.streamedRunStart(seed:)`. Docs: save-format.md,
world-streaming.md, host-and-input.md, liquid-flow-velocity.md, PLAN.md,
README.md.

Verification: focused run 90 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh
--quick` green (4195 xctest, 65 swift-testing, 0 warnings); hosted tests 41
executed, 0 failures (edited wand survives Save & Quit then Continue; v4 slot
refused byte-identical; Restart and New Run give the starting wand). Code
review APPROVE; QA ACCEPT WITH LIMITS; PO ACCEPT.

Showcase scenario: exempt (persistence only, no visible change).

Also fixed: four SandboxScenariosTests lighting tests failed on a clean `main`
(sandbox-cave-backgrounds made scenario captures render the biome background;
the tests' expected rasters had none). The branch's test-only commit passes
`.cave(run.biomeName)` to those rasters; `SandboxScenariosTests` 191 passed.

Unverified: the loaded-wand HUD on screen (visual check UNVERIFIED: no
headless route saves a streamed run with an edited wand and continues it; the
launch captured the title only); the save-size table in save-format.md was
not re-measured (the doc says at most 194 bytes more); wand cast state and
the wand rng are not saved (idle and reseeded from the run seed on load), so
casts after Continue can differ from an uninterrupted run; no iPhone
evidence. `SnapshotAssemblyCacheTests/testRepeatedCleanBuildAllocatesNothing`
failed once under background load in an implementer's quick run, passed
standalone and in the tester's full run.

Known nits left unfixed to keep the approved review valid: a dead
`.invalidWand(.capacity)` catch in the encoder, a theoretical empty-registry
`?? 0` in `maximumBlueprintIdByteCount`, the stale test name
`testStreamedSaveFormatIsUnchangedAndDropsCreatureRelations`.
