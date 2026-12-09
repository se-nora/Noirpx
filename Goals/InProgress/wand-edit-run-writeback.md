---
id: wand-edit-run-writeback
title: Wand edits and the selected slot live in the run (sanctuary exit, next level, save)
status: inprogress
priority: 6
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [simulation-worker, spell-system, persistence-core]
runner: claude
---

## Why

The run's wand has two owners that disagree. `CaveRun.wands[0]` is what level
transitions, sanctuary exit and saving read; the worker's `WandController.wand`
is what casting and the HUD read. A committed wand edit, a discarded edit and a
slot cycle change only the controller (`AppleHost/SimulationWorker.swift`:
`.commitWandEdit`, `.discardWandEdit`, `.cycleWandSlot`). Every path that
rebuilds the controller from the run (`applyNewRun` after `exitSanctuary`,
`nextLevel`, a sanctuary purchase, a load) therefore drops the edit and the
selected slot, and a save (`RunSavePreparation.saveState(run:wandController:)`
in `Sources/GamePresentation/RunPersistenceFlow.swift`, then
`run.makeSaveState`) stores the unedited slots and slot index, as does the
slot card's `SaveSlotMetadataExtraction.wandSummary`. The selected-slot loss is
reachable today: cycle the slot, save, load. The edit loss becomes reachable as
soon as the app can enter the sanctuary. The player's wand must be one fact with
one owner.

## Scope

Files: `Sources/SimulationCore/Session/CaveRun.swift` (new wand mutation
methods), `AppleHost/SimulationWorker.swift` (the three handlers and the
sanctuary purchase path), `Sources/GamePresentation/SnapshotBundle.swift` (doc
comment), `Sources/GamePresentation/RunPersistenceFlow.swift` only if a
parameter becomes redundant, tests in `Tests/SimulationCoreTests/`,
`Tests/GamePresentationTests/` and `AppleHostTests/`.

1. **One owner.** `CaveRun` gains the methods that change the active wand's
   slots and selected slot: commit a slot buffer, and set or cycle the selected
   slot. They validate (slot count equals the wand's, index in range) and refuse
   anything else with a typed result. They are SimulationCore API, testable
   without the host.
2. **Worker.** `.commitWandEdit` and `.cycleWandSlot` call the run's method
   first and then mirror the result into the controller; `.discardWandEdit`
   leaves the run untouched and resets the controller's edit buffer from the
   run. The worker holds no wand rule of its own.
3. **Purchase.** Buying a spell or wand in the sanctuary after a committed edit
   keeps the edit: the purchase acts on the run's already edited wand, and the
   controller rebuilt afterwards equals it.
4. **Carry.** `exitSanctuary`, `nextLevel`, save, load and the slot card's wand
   summary all show the edited slots and the selected slot, because they read
   the run.
5. **Docs.** The `SnapshotBundle.activeWand` comment states the single owner
   and no longer says the controller does not write back.

Non-goals:
- Save payload format, `SaveCodec`, digests and replay goldens (wands are
  serialized from `CaveRun.wands` already).
- Mana, cooldown and cast-state persistence beyond what `saveState` takes from
  the controller today.
- Streamed runs: `StreamedRun` has no wands, its handlers keep acting on the
  controller only.
- Secondary wands, wand editor layout, wand part assembly.

Assumption: mana and cooldowns stay controller-owned runtime state; only slots
and the selected slot move to the run.

## Acceptance

- `scripts/checks.sh <worktree> --full` passes; golden digests and replay
  goldens are unchanged.
- SimulationCore test: commit a slot buffer to a run in the sanctuary, call
  `exitSanctuary()`; the new run's `wands[0].slots` equal the buffer. The same
  through `nextLevel` with the no-sanctuary modifier.
- SimulationCore test: set the selected slot to 2, then `makeSaveState`,
  encode, decode and `restore`; the restored `activeSlotIndex` is 2.
- SimulationCore tests named for intent: a buffer with the wrong slot count and
  an out-of-range slot index are refused and leave the run equal to before.
- SimulationCore test: commit an edit, buy a spell offer; the wand holds the
  edited slots plus the bought spell.
- GamePresentation test over the save path (`RunSavePreparation.saveState` to
  `SaveSlotMetadataExtraction.wandSummary`): after a committed edit the summary
  names the edited spells.
- AppleHostTests, reachable without a sanctuary: send the worker
  `.cycleWandSlot`, save, load; the published `activeWand` selected slot equals
  the cycled one. A second test: `.discardWandEdit` after buffer changes leaves
  the run's wand and the published wand equal to the pre-edit wand.
- `grep -n "does not write back" Sources/GamePresentation/SnapshotBundle.swift`
  returns nothing.
- macOS app builds and launches.
- Showcase scenario: none fits. The sandbox ignores wand input and has no
  sanctuary, level change or save, so it cannot show an edit surviving any of
  them; `## Result` says so. The change has no visible effect apart from the
  wand staying what the player set.

## Result

`CaveRun.wands[0]` is now the single owner of the active wand's slots and
selected slot. New checked `CaveRun` methods (`commitActiveWandSlots`,
`selectActiveWandSlot`, `cycleActiveWandSlot`, `placeSpellInActiveWand`) return
a typed `ActiveWandEditResult` and change nothing on refusal. The worker's
`.commitWandEdit`, `.cycleWandSlot`, `.discardWandEdit` (payload ignored) and
cave-run craft delivery change the run first and copy only the changed fields
into the `WandController` (cycle: the index; craft: the one slot), so live
cooldowns survive. `Wand.slotIndexForNewSpell` is the one "first empty, else
selected" rule for craft delivery and the sanctuary purchase. Docs:
`AppleHost/SnapshotBundle.swift` (the file's real path), `docs/interfaces/hud.md`,
`docs/interfaces/spells-crafting.md`. New suites: `CaveRunActiveWandTests` (11),
`WorkerWandOwnershipTests` (5, in the `checks.sh --full` hosted step), plus
`RunPersistenceFlowTests.testSaveSummaryNamesCommittedWandEdit`. Red on main:
a cycled slot came back as 0 instead of 2 after save and restore.

QA: ACCEPT WITH LIMITS. PO: ACCEPT. Visual check PASS (Release build; headless
title and cave run with the wand HUD).

Unverified:
- No live in-app input: slot cycle, edit/discard and save/load were proven by
  worker-level and SimulationCore tests, not driven in the running app.
- The sanctuary cannot be entered from the UI; carry-over through
  `exitSanctuary`, `nextLevel` and purchase is proven only by SimulationCore tests.
- Live-cooldown preservation is checked over one pump (seed 500, at least 498).
- No iOS build or physical device; streamed runs unchanged and covered only by
  the existing suites.
- Showcase: none fits. The sandbox ignores wand input and has no sanctuary,
  level change or save, so it cannot show an edit surviving any of them.
- `AppleHost/InputSlot.swift:154` doc comment on `.discardWandEdit` is stale for
  cave runs; deferred to `wand-command-doc-comments`.
