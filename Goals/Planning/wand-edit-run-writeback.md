---
id: wand-edit-run-writeback
title: Committed wand edits persist into the run (sanctuary exit, next level, save)
status: planning
priority: 8
track: noita
depends: []
blocked-by: []
areas: [simulation-worker, spell-system, persistence-core]
complexity: 4
runner: claude
---

## Why

PLAN.md pillar on wand building and run structure. A wand edit committed in the
sanctuary is applied only to the worker's `WandController.wand`
(`AppleHost/SimulationWorker.swift` `.commitWandEdit` / `.discardWandEdit`, Cave
Run and streamed handlers). `CaveRun.wands[0]` never changes. Leaving the
sanctuary (`CaveRun.exitSanctuary` copies `wands`, then `applyNewRun` rebuilds
the controller from `newRun.wands[0]`) and the next level therefore drop the
edit, and a save (`RunSavePreparation.saveState` -> `run.makeSaveState`) stores
the unedited wand. The slot selected with `[` / `]` (`activeSlotIndex`) is lost
the same way. The HUD hides this while in the sanctuary because
`SnapshotBundle.activeWand` reads the controller. Found by reading the code; no
test or GUI run has reproduced it yet.

## Scope

**In scope:**
- One owner for the active wand's slots and selected slot: a committed edit, a
  discard and a slot cycle update `CaveRun.wands[0]` through a SimulationCore
  method on `CaveRun`, testable without the host, as well as the controller. The
  worker calls that method; it adds no wand rule of its own.
- Leaving the sanctuary, the next level, save and load all carry the edited
  slots and selected slot.
- Keep the `SnapshotBundle.activeWand` doc comment true (drop the "does not
  write back" note once it no longer applies).

**Out of scope:**
- Save payload format, SaveCodec, digests and replay goldens (wands are already
  serialized from `CaveRun.wands`)
- Secondary-wand editing, wand-editor UI or layout changes
- Mana, cooldown or cast-state persistence beyond what is saved today

## Acceptance

- [ ] A SimulationCore test: commit a slot buffer to a CaveRun in the sanctuary,
      call `exitSanctuary()`, and the new run's `wands[0].slots` equal the
      buffer; the same holds for `nextLevel`.
- [ ] A test following the worker save path (RunSavePreparation -> SaveCodec ->
      SaveSlotMetadataExtraction -> SaveStore -> load -> CaveRun.restore): after
      a committed edit, the restored `wands[0].slots`, `activeSlotIndex` and the
      sidecar `wandSummary` match the edited wand.
- [ ] Discarding an edit leaves `CaveRun.wands[0]` equal to the pre-edit wand
      (negative test).
- [ ] A host test or Release GUI check: edit the wand in the sanctuary, leave
      it, and the HUD wand strip and the first cast use the edited slots.
- [ ] Golden digests and replay goldens unchanged.
- [ ] `scripts/checks.sh <worktree> --full` passes.
- [ ] Showcase: refinement decides whether a sandbox scenario can show an edited
      wand surviving a level change. If none fits, the Result says why.

## Result

Written at delivery.
