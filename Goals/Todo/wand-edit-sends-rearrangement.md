---
id: wand-edit-sends-rearrangement
title: A wand edit sends the new order, not a copy of the spells
status: todo
priority: 23
complexity: 4
epic: spells-and-wands
depends: [run-owns-wand]
blocked-by: []
areas: [sim-rules, simulation-worker, app-host]
runner: claude
---

## Why

Committing a wand edit sends a full copy of the wand's slots, cooldowns
included, and the run replaces its own slots with it. Whatever happened to the
wand since the edit began is overwritten. In a live world, where the wand keeps
cooling down during the edit, this puts old cooldowns back.

It also lets an edit outlive its run. Found by reading the code, not by playing:
open the wand editor in a sanctuary, pause, choose New Run. The editor is still
open on level 1, and committing puts the old run's spells into the new wand when
both wands have the same number of slots. `beginRunReset` does not close the
editor, and neither the worker nor `CaveRun.commitActiveWandSlots` checks that
the player is in a sanctuary.

The project owner settled the design below on 2026-12-30.

## Scope

Names are from 2026-12-30; search again before editing.

### 1. The command

- `.commitWandEdit` carries a rearrangement instead of `[Spell?]`: for each slot,
  the number of the original slot whose spell it now holds, or empty. It also
  carries the spell ids per slot that the edit started from.
- `GameModel` edits this rearrangement. The panel shows the same result as today:
  moving a spell takes it out and inserts it, shifting the spells between;
  removing a spell leaves an empty slot.
- Discarding sends nothing (`run-owns-wand` deleted the discard command).

### 2. The run

- The run applies the rearrangement to its own live wand. A spell moves together
  with its cooldown and modifier flag. Mana, the firing sequence, the selected
  slot and the wand's stats are left alone.
- It refuses, changes nothing and returns a reason when:
  - editing is not allowed: a Cave Run outside a sanctuary, or a streamed run
    (until `streamed-shop-wand-editing` allows it at the counter);
  - the wand's spells are not the ones the edit started from;
  - the slot count differs, a slot number is out of range, or one original slot
    is used twice.
- The rule that rearranges a wand exists once, usable by both kinds of run.
- Delete `CaveRun.commitActiveWandSlots`. Extend `ActiveWandEditResult` for the
  new reasons and drop cases that nothing returns any more.
- The worker logs a refusal with its reason.

### 3. The editor closes with its run

- A run start (restart, new run, load, scenario) closes an open wand edit without
  committing it. Keep this small: `editing-session` replaces it with one rule for
  all three editors.

### 4. Tests and docs

- Tests that used a commit only to fill a wand outside a sanctuary (such as the
  craft test in `WorkerWandOwnershipTests`) fill it another way, for example
  `placeSpellInActiveWand`. Add no production code that only tests call.
- Bring up to date: `docs/interfaces/spells-crafting.md`,
  `docs/interfaces/host-and-input.md` and `docs/interfaces/hud.md` where they
  describe the edit buffer or the commit.

### Non-goals

- Which of the two wands is edited (`sanctuary-purchase-target-wand`).
- Wand editing in a streamed run (`streamed-shop-wand-editing`).
- Moving the editors out of `GameModel` (`editing-session`).

## Acceptance

- [ ] A regression test plays the reported path through `GameModel`: open the
      wand editor in a sanctuary, pause, New Run. The editor is closed and the
      new run's wand has its own spells. `## Result` says whether the test failed
      before the fix.
- [ ] A test starts an edit, lets a slot's cooldown change, then commits: the
      spell is in its new slot with the current cooldown, not the one from the
      start of the edit.
- [ ] A test per refusal reason in section 2 finds the wand unchanged. One of
      them sends a commit to a Cave Run that is not in a sanctuary.
- [ ] A spell cannot be duplicated: a rearrangement that names a slot twice is
      refused.
- [ ] `grep -rnE 'commitActiveWandSlots|commitWandEdit\(buffer' AppleHost AppleHostTests Sources Tests docs`
      returns nothing.
- [ ] Digest pins, replay gate results and `Tests/ScenarioFingerprints/` are
      unchanged. Saved bytes keep their format.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0.
- [ ] No showcase scenario: the change shows only in a menu, which a scenario
      does not open.

## Result

Written at delivery.
