---
id: active-wand-switch
title: Number keys 1-4 choose which wand is active
status: todo
priority: 11
complexity: 7
epic: spells-and-wands
depends: [run-owns-wand, run-casts-held-input, run-readout]
blocked-by: []
areas: [sim-rules, persistence-core, simulation-worker, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillars 3 and 4. The run starts with two wands but the second one (ice
shard and waterjet) cannot be used. The owner wants number keys to switch wands
(2026-12-30). This is the smallest playable slice of the inventory.

## Scope

- A selected wand index in `CaveRun` (`Sources/SimulationCore/Session/CaveRun.swift`,
  today `wands[0]` everywhere) and one command that selects a slot.
- Casting, the spell-slot keys, the wand editor, crafting, part assembly and
  sanctuary purchases all use the selected wand.
- Each wand keeps its own mana, cooldowns and random stream; every carried wand
  keeps recovering. This replaces the single live wand that `run-owns-wand`
  moves into the run.
- `InventoryLimits.standard` starts here with the active wand count (4). Number
  keys for those slots; HUD bar of four wand slots with the selected one marked,
  two of them empty at first; click or tap on a slot selects it.
- A switch takes effect at a tick boundary and ends the old wand's cast.
  Choosing an empty or missing slot changes nothing.
- Number keys stop choosing brush materials
  (`AppleHost/InputMetalView_macOS.swift`): F and the Q picker stay, the picker
  drops its number labels, and `scripts/headless-states/died.script`, which
  presses 8, is updated.
- The index is saved; `SaveCodec.rulesVersion` goes up.
- Overlaps: whichever lands second of this and `keyboard-mouse-host-wiring` adds
  the wand keys as `InputAction` cases. `cave-run-save-live-wand` must then save
  every wand's state.

Non-goals: more than the two starting wands (`wand-active-slots`), stored slots,
the streamed run, touch casting.

## Acceptance

- Pressing 2 makes the second wand cast: its mana drops and the first wand's
  does not.
- A bought or crafted spell lands only in the selected wand, a bought wand
  replaces only the selected one, and part assembly rebuilds the selected one.
- Switching while cast is held stops the old wand's cast sequence.
- Keys 3, 4 (empty) and 5-0 change nothing in a run and select no brush.
- The index survives save, load and the next level; an older save is refused as
  today.
- A run that never switches keeps its digests.
- The HUD bar shows in a narrow portrait UICatalog picture.
- A showcase scenario casts with both wands.

## Result

Written at delivery.
