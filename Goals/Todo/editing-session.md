---
id: editing-session
title: One module runs crafting, wand editing and wand assembly
status: todo
priority: 23
complexity: 6
epic: spells-and-wands
depends: [wand-edit-sends-rearrangement, run-readout]
blocked-by: []
areas: [game-presentation, app-host, hud, simulation-worker, tests-infra, docs-interfaces]
runner: claude
---

## Why

Crafting, wand editing and wand assembly are three editors with the same life:
open, change something, confirm or cancel, close when the player leaves. Their
rules sit in `GameModel` as separate fields and checks, and they differ by
accident:

- Crafting opens on top of a wand edit or an assembly; the other two refuse each
  other.
- Crafting and assembly close by themselves when they are no longer allowed; a
  wand edit does not.
- Ingredients left in the crafting grid survive into a new run.
- Escape closes an assembly, but pauses the game during crafting or a wand edit.

The rules can only be tested by building a whole `GameModel` with a worker. A
streamed run is about to get the same editors
(`streamed-shop-wand-editing`), which would copy the checks again.

The project owner settled the design below on 2026-12-30.

## Scope

Names are from 2026-12-30; search again before editing.

### 1. The module

`EditingSession` in `Sources/GamePresentation`: a value type without UI, worker or
clock. It holds which editor is open and what is in it, and the crafting grid.
It takes a button press together with the current facts of the run, and returns
the change to send to the run, or nothing. `GameModel` passes presses in and
sends what comes out. It holds no editing rule and no editing state of its own.

The facts are what the rules need and no more: the run generation, whether
crafting and whether wand editing are allowed (`CraftingGating` stays the one
source), the active wand, the carried parts, and the selected material. Exact
names and signatures are the implementer's choice.

The changes it can return are the three commands of today: craft, commit a wand
edit, assemble a wand.

### 2. The rules

- **One editor at a time.** While one is open, the others do not open. The
  crafting key closes crafting when crafting is open, and does nothing while
  another editor is open.
- **One closing rule.** An open editor closes when the run generation changes (a
  new run, a load, the next level) or when it is no longer allowed. Changes that
  were not confirmed are dropped. This replaces the separate checks in
  `update(at:)`, `exitSanctuary` and `beginRunReset`, and the one that
  `wand-edit-sends-rearrangement` added.
- **Ingredients.** The crafting grid is emptied when a run starts (new run,
  restart, load, scenario). It keeps its ingredients between the levels of one
  run and when the panel closes. The run generation also changes between levels,
  so the session has to be told that a run started.
- **Escape** closes the editor that is on screen, whichever it is. A wand edit is
  dropped, as with its Discard button. It no longer pauses the game while
  crafting or wand editing is open; the next Escape does. Escape on the pause
  screen still resumes and leaves the editor open. An editor covered by another
  screen is not affected. The order of `handleEscape` before the editors stays.
- A press on an editor that is not on screen does nothing.
- **A craft waiting for its answer** works as today: the grid takes no input, no
  second craft starts and no wand edit or assembly opens; the ingredients leave
  the grid only when the spell was delivered. A run start drops the waiting
  craft, and an answer that arrives later is ignored.
- Everything else stays as it is: picking and moving spells, the default parts of
  an assembly and cycling through them, one free unit of the selected material
  per grid slot.

### 3. The HUD state

- `DisplayListState` has one editing value: nothing open, crafting with its grid,
  wand edit with its slots and picked slot, or assembly with its display. It
  replaces `showCraftingGrid`, `craftingGrid`, `wandEditMode`, `wandEditBuffer`,
  `wandEditSourceSlot` and `wandAssembly`. Two editors at once can then not be
  drawn.
- `craftingAllowed` stays (`touch-remaining-actions` uses it for a button).
- The panels, `SanctuaryPanel`, `HUDRender` and `CaptureComparison` read the one
  value. Each panel looks as before.

### 4. The commands the worker ignores

Delete `.toggleGrid`, `.placeInGrid` and `.clearGridSlot` from `SimulationCommand`
and stop sending them: the worker does nothing with them. The input adapters'
`CraftingAction` cases with the same names stay.

### 5. Tests

- The rules of section 2 are tested on `EditingSession` directly, without a
  `GameModel`.
- Delete the tests in `CraftingDeliveryTests`, `WandAssemblyHostTests` and
  `LevelCompleteTransitionTests` that repeat such a rule. Do not keep both.
- Keep these through the real app path: a craft in a Cave Run and in a streamed
  run, a wand edit committed, a wand assembled, the wand edit regression test
  (pause, New Run), and Escape for each editor.
- Tests change editors through presses, not by setting fields. Add no production
  code that only tests call.

### 6. Docs

- `docs/interfaces/hud.md` (crafting, wand edit and assembly panels, Escape),
  `docs/interfaces/spells-crafting.md` (crafting delivery and gating),
  `docs/interfaces/host-and-input.md`, and the key table in `README.md`.
- `docs/GLOSSARY.md`: **Editing session**, the one open editor (crafting, wand
  edit or wand assembly) and what the player has changed in it so far.

### Non-goals

- Which of the two wands is edited (`sanctuary-purchase-target-wand`).
- Editors in a streamed run beyond today's crafting
  (`streamed-shop-wand-editing`).
- Moving crafting into the input snapshot (`worker-snapshot-one-shots`).
- The sanctuary shop and perk panels, new edit features, new looks.

## Acceptance

- [ ] `GameModel` has none of `showCraftingGrid`, `craftingGrid`, `pendingCraft`,
      `wandEditMode`, `wandEditBuffer`, `wandEditSourceSlot` or `wandAssembly`,
      and `DisplayListState` has one editing value instead of its six fields.
- [ ] A direct test for every rule in section 2. The one-editor rule and the
      closing rule are tested for every editor by looping over them.
- [ ] A direct test shows that the ingredients survive the next level and are
      gone after a new run, a restart and a load.
- [ ] The app path tests of section 5 pass. `## Result` lists each deleted test
      with the direct test that replaces it.
- [ ] A search finds no use of the three deleted commands.
- [ ] The `UICatalog` pictures of the three panels are unchanged.
- [ ] Digest pins, replay gate results and `Tests/ScenarioFingerprints/` are
      unchanged.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0, and the
      macOS and iOS builds succeed with no new warning.
- [ ] In the Release macOS app, launched muted: in a sanctuary, open and close
      each editor with Escape, commit a wand edit and craft a spell.
- [ ] No showcase scenario: the change shows only in menus, which a scenario does
      not open.

## Result

Written at delivery.
